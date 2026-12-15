#include <MaaFramework/MaaAPI.h>

#include <chrono>
#include <fstream>
#include <iostream>
#include <memory>
#include <string>

int main(int argc, char** argv)
{
    if (argc == 2 && std::string(argv[1]) == "--smoke") {
        for (auto method : { MaaPlayCoverScreencapMethod_PlayTools, MaaPlayCoverScreencapMethod_ScreenCaptureKit }) {
            auto* controller = MaaPlayCoverControllerCreateV2("127.0.0.1:1717", "maa.playcover", method);
            if (!controller) {
                return 1;
            }
            MaaControllerDestroy(controller);
        }
        std::cout << MaaVersion() << " loaded both PlayCover methods" << std::endl;
        return 0;
    }
    if (argc != 3 || (std::string(argv[2]) != "sck" && std::string(argv[2]) != "legacy")) {
        std::cerr << "Usage: playcover_test host:port sck|legacy\n";
        return 2;
    }
    const std::string mode = argv[2];
    auto* ctrl = mode == "sck" ? MaaPlayCoverControllerCreateV2(argv[1], "maa.playcover", MaaPlayCoverScreencapMethod_ScreenCaptureKit)
                               : MaaPlayCoverControllerCreate(argv[1], "maa.playcover");
    if (!ctrl) {
        return 1;
    }
    std::unique_ptr<MaaController, decltype(&MaaControllerDestroy)> owner(ctrl, MaaControllerDestroy);
    bool raw = true;
    MaaControllerSetOption(ctrl, MaaCtrlOption_ScreenshotUseRawSize, &raw, sizeof(raw));
    auto wait = [ctrl](MaaCtrlId id) {
        return MaaControllerWait(ctrl, id) == MaaStatus_Succeeded;
    };
    std::cout << MaaVersion() << " " << mode << " " << argv[1] << std::endl;
    if (!wait(MaaControllerPostConnection(ctrl))) {
        std::cerr << "PlayTools connection failed\n";
        return 1;
    }
    std::unique_ptr<MaaImageBuffer, decltype(&MaaImageBufferDestroy)> frame(MaaImageBufferCreate(), MaaImageBufferDestroy);
    auto capture = [&](const std::string& label) {
        const auto start = std::chrono::steady_clock::now();
        if (!wait(MaaControllerPostScreencap(ctrl)) || !MaaControllerCachedImage(ctrl, frame.get())) {
            std::cerr << label << " capture failed\n";
            return false;
        }
        const auto elapsed = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - start);
        const auto path = mode + "-" + label + ".png";
        std::cout << path << " " << MaaImageBufferWidth(frame.get()) << "x" << MaaImageBufferHeight(frame.get()) << " " << elapsed.count()
                  << " ms" << std::endl;
        std::ofstream file(path, std::ios::binary);
        const auto* data = reinterpret_cast<const char*>(MaaImageBufferGetEncoded(frame.get()));
        file.write(data, static_cast<std::streamsize>(MaaImageBufferGetEncodedSize(frame.get())));
        return file.good();
    };
    if (!capture("first")) {
        return 1;
    }
    std::cout << "Change the game screen manually, then press Return." << std::endl;
    std::cin.get();
    if (!capture("changed") || !capture("steady") || !wait(MaaControllerPostInactive(ctrl))) {
        return 1;
    }
    std::cout << "Inactive. Check the recording indicator, then press Return to resume." << std::endl;
    std::cin.get();
    return capture("resumed") ? 0 : 1;
}
