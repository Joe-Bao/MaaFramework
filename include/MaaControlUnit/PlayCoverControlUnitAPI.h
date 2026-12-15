#pragma once

#include "MaaControlUnit/ControlUnitAPI.h"
#include "MaaFramework/MaaDef.h"

#ifdef __cplusplus
extern "C"
{
#endif

    MAA_CONTROL_UNIT_API const char* MaaPlayCoverControlUnitGetVersion();

    MAA_CONTROL_UNIT_API MaaControlUnitHandle MaaPlayCoverControlUnitCreate(const char* address, const char* uuid);

    /// Select PlayTools (legacy default) or ScreenCaptureKit for capture.
    MAA_CONTROL_UNIT_API MaaControlUnitHandle
        MaaPlayCoverControlUnitCreateV2(const char* address, const char* uuid, MaaPlayCoverScreencapMethod screencap_method);

    MAA_CONTROL_UNIT_API void MaaPlayCoverControlUnitDestroy(MaaControlUnitHandle handle);

#ifdef __cplusplus
}
#endif
