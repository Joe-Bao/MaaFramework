#include "PlayCoverStream.h"

#include <chrono>
#include <condition_variable>
#include <mutex>
#include <type_traits>

#import <ScreenCaptureKit/ScreenCaptureKit.h>

#include "MaaUtils/Logger.h"

// The queue may finish delivering frames after the controller has released its stream.
// Keep all callback state on the output object, independent of the controller.
API_AVAILABLE(macos(12.3))
@interface MaaPlayCoverOutput : NSObject <SCStreamOutput, SCStreamDelegate> {
    std::mutex _mutex;
    std::condition_variable _ready;
    CVPixelBufferRef _latest;
    bool _stopped;
    bool _receivedFrame;
}
- (bool)stopped;
- (void)fail:(NSError*)error;
- (CVPixelBufferRef)copyFrame CF_RETURNS_RETAINED;
@end

@implementation MaaPlayCoverOutput
- (void)dealloc
{
    CVPixelBufferRelease(_latest);
}

- (void)fail:(NSError*)error
{
    LogError << "PlayCover stream failed:" << error.localizedDescription.UTF8String;
    std::lock_guard lock(_mutex);
    _stopped = true;
    _ready.notify_all();
}

- (void)stream:(SCStream*)stream didStopWithError:(NSError*)error
{
    [self fail:error];
}

- (void)stream:(SCStream*)stream didOutputSampleBuffer:(CMSampleBufferRef)sample ofType:(SCStreamOutputType)type
{
    if (type != SCStreamOutputTypeScreen || !CMSampleBufferIsValid(sample)) {
        return;
    }
    NSArray* attachments = (__bridge NSArray*)CMSampleBufferGetSampleAttachmentsArray(sample, false);
    NSDictionary* frame = attachments.firstObject;
    NSNumber* status = frame[SCStreamFrameInfoStatus];
    if (!status || status.integerValue == SCFrameStatusIdle) {
        return;
    }

    std::lock_guard lock(_mutex);
    if (status.integerValue == SCFrameStatusComplete || status.integerValue == SCFrameStatusStarted) {
        CVPixelBufferRef buffer = CMSampleBufferGetImageBuffer(sample);
        if (!buffer) {
            return;
        }
        CVPixelBufferRetain(buffer);
        CVPixelBufferRelease(_latest);
        _latest = buffer;
        _receivedFrame = true;
    }
    else {
        if (status.integerValue == SCFrameStatusStopped) {
            _stopped = true;
        }
        CVPixelBufferRelease(_latest);
        _latest = nullptr;
    }
    _ready.notify_all();
}

- (bool)stopped
{
    std::lock_guard lock(_mutex);
    return _stopped;
}

- (CVPixelBufferRef)copyFrame
{
    std::unique_lock lock(_mutex);
    if (!_receivedFrame && !_stopped) {
        _ready.wait_for(lock, std::chrono::seconds(5), [&] { return _receivedFrame || _stopped; });
    }
    return _stopped || !_latest ? nullptr : CVPixelBufferRetain(_latest);
}
@end

MAA_CTRL_UNIT_NS_BEGIN

namespace
{
class API_AVAILABLE(macos(12.3)) WindowStream final : public PlayCoverStream
{
public:
    WindowStream(SCStream* stream, MaaPlayCoverOutput* output)
        : stream_(stream)
        , output_(output)
    {
    }

    ~WindowStream() override
    {
        LogDebug << "Releasing PlayCover stream";
        [stream_ stopCaptureWithCompletionHandler:nil];
    }

    bool stopped() const override { return [output_ stopped]; }

    bool capture(cv::Mat& image) override
    {
        @autoreleasepool {
            CVPixelBufferRef buffer = [output_ copyFrame];
            if (!buffer) {
                LogError << "No PlayCover window frame available";
                return false;
            }
            if (CVPixelBufferLockBaseAddress(buffer, kCVPixelBufferLock_ReadOnly) != kCVReturnSuccess) {
                CVPixelBufferRelease(buffer);
                return false;
            }
            auto unlock = [](CVPixelBufferRef pixel) {
                CVPixelBufferUnlockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
                CVPixelBufferRelease(pixel);
            };
            std::unique_ptr<std::remove_pointer_t<CVPixelBufferRef>, decltype(unlock)> guard(buffer, unlock);
            cv::Mat bgra(
                static_cast<int>(CVPixelBufferGetHeight(buffer)), static_cast<int>(CVPixelBufferGetWidth(buffer)), CV_8UC4,
                CVPixelBufferGetBaseAddress(buffer), CVPixelBufferGetBytesPerRow(buffer));
            cv::cvtColor(bgra, image, cv::COLOR_BGRA2BGR);
            return true;
        }
    }

private:
    SCStream* stream_;
    MaaPlayCoverOutput* output_;
};
} // namespace

std::unique_ptr<PlayCoverStream> PlayCoverStream::create(const PlayToolsClient::WindowInfo& info)
{
    if (@available(macOS 12.3, *)) {
        @autoreleasepool {
            NSString* bundle = [NSString stringWithUTF8String:info.bundle_id.c_str()];
            NSString* portTag = [NSString stringWithFormat:@":%u]", static_cast<unsigned>(info.port)];
            dispatch_semaphore_t ready = dispatch_semaphore_create(0);
            __block SCWindow* target = nil;
            [SCShareableContent getShareableContentExcludingDesktopWindows:YES
                                                       onScreenWindowsOnly:YES
                                                         completionHandler:^(SCShareableContent* content, NSError* error) {
                                                             if (error) {
                                                                 LogError << "Cannot enumerate PlayCover windows:"
                                                                          << error.localizedDescription.UTF8String;
                                                             }
                                                             for (SCWindow* window in content.windows) {
                                                                 if ([window.owningApplication.bundleIdentifier isEqualToString:bundle] &&
                                                                     [window.title containsString:portTag]) {
                                                                     target = window;
                                                                     break;
                                                                 }
                                                             }
                                                             dispatch_semaphore_signal(ready);
                                                         }];
            if (dispatch_semaphore_wait(ready, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC)) != 0 || !target) {
                LogError << "Cannot locate PlayCover window" << VAR(info.bundle_id) << VAR(info.port);
                return nullptr;
            }

            SCContentFilter* filter = [[SCContentFilter alloc] initWithDesktopIndependentWindow:target];
            SCStreamConfiguration* config = [[SCStreamConfiguration alloc] init];
            config.width = info.width;
            config.height = info.height;
            config.scalesToFit = YES;
            config.showsCursor = NO;
            config.pixelFormat = kCVPixelFormatType_32BGRA;
            config.colorSpaceName = kCGColorSpaceSRGB;
            config.minimumFrameInterval = CMTimeMake(1, 60);
            // RECT is in window points. SIZE is in PlayTools touch coordinates.
            int title_height = info.rect[3] - info.rect[7];
            if (title_height > 0) {
                config.sourceRect = CGRectMake(0, title_height, info.rect[6], info.rect[7]);
            }

            MaaPlayCoverOutput* output = [[MaaPlayCoverOutput alloc] init];
            SCStream* stream = [[SCStream alloc] initWithFilter:filter configuration:config delegate:output];
            dispatch_queue_t queue = dispatch_queue_create("MaaPlayCover.frames", DISPATCH_QUEUE_SERIAL);
            NSError* error = nil;
            if (![stream addStreamOutput:output type:SCStreamOutputTypeScreen sampleHandlerQueue:queue error:&error]) {
                LogError << "Cannot attach PlayCover stream output:" << error.localizedDescription.UTF8String;
                return nullptr;
            }
            LogDebug << "Starting PlayCover stream" << VAR(info.port);
            [stream startCaptureWithCompletionHandler:^(NSError* startError) {
                if (startError) {
                    [output fail:startError];
                }
            }];
            return std::make_unique<WindowStream>(stream, output);
        }
    }
    LogError << "ScreenCaptureKit requires macOS 12.3 or later";
    return nullptr;
}

MAA_CTRL_UNIT_NS_END
