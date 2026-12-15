#pragma once

#include <memory>

#include "Client/PlayToolsClient.h"
#include "MaaUtils/NoWarningCV.hpp"

MAA_CTRL_UNIT_NS_BEGIN

class PlayCoverStream
{
public:
    static std::unique_ptr<PlayCoverStream> create(const PlayToolsClient::WindowInfo& info);
    virtual ~PlayCoverStream() = default;
    virtual bool stopped() const = 0;
    virtual bool capture(cv::Mat& image) = 0;
};

MAA_CTRL_UNIT_NS_END
