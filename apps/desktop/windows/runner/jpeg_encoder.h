#pragma once

/// WIC JPEG 编码器（Windows 专用）：把一段紧凑 BGRA 画布编成 JPEG 字节。
///
/// 桌面复制采集与摄像头采集共用同一份实现，避免两处编码参数漂移。
/// 非 Windows 平台不包含本文件。

#include <windows.h>

#include <ocidl.h>
#include <wincodec.h>

#include <cstdint>
#include <vector>

#include "video_frame_util.h"

namespace mesh_capture {

/// COM 指针统一释放入口；重复释放安全（置空）。
template <typename T>
void Release(T** pointer) {
  if (pointer != nullptr && *pointer != nullptr) {
    (*pointer)->Release();
    *pointer = nullptr;
  }
}

class JpegWriter {
 public:
  ~JpegWriter() { Release(&factory_); }

  /// `alpha_opaque`：源数据 alpha 通道不可信（例如 GDI `GetDIBits` 出来的 32 位
  /// BI_RGB 缓冲 alpha 恒为 0）时置 true，按 32bppBGR 读，避免被当成透明。
  bool Encode(const BYTE* bgra, int width, int height, int stride,
              int max_long_side, int quality, std::vector<uint8_t>* out,
              bool alpha_opaque = false) {
    if (bgra == nullptr || out == nullptr || width <= 0 || height <= 0 ||
        stride < width * 4) {
      return false;
    }
    if (!EnsureFactory()) {
      return false;
    }
    const mesh_video::FrameSize target =
        mesh_video::FitWithin(width, height, max_long_side);
    if (target.width <= 0 || target.height <= 0) {
      return false;
    }

    IWICBitmap* bitmap = nullptr;
    const GUID& pixel_format =
        alpha_opaque ? GUID_WICPixelFormat32bppBGR : GUID_WICPixelFormat32bppBGRA;
    HRESULT hr = factory_->CreateBitmapFromMemory(
        static_cast<UINT>(width), static_cast<UINT>(height), pixel_format,
        static_cast<UINT>(stride),
        static_cast<UINT>(stride) * static_cast<UINT>(height),
        const_cast<BYTE*>(bgra), &bitmap);
    if (FAILED(hr) || bitmap == nullptr) {
      return false;
    }

    IWICBitmapSource* source = bitmap;
    IWICBitmapScaler* scaler = nullptr;
    if (target.width != width || target.height != height) {
      if (SUCCEEDED(factory_->CreateBitmapScaler(&scaler)) &&
          scaler != nullptr &&
          SUCCEEDED(scaler->Initialize(
              bitmap, static_cast<UINT>(target.width),
              static_cast<UINT>(target.height),
              WICBitmapInterpolationModeFant))) {
        source = scaler;
      }
    }

    bool encoded = false;
    IStream* stream = nullptr;
    if (SUCCEEDED(CreateStreamOnHGlobal(nullptr, TRUE, &stream)) &&
        stream != nullptr) {
      encoded = EncodeToStream(source, stream, target.width, target.height,
                              quality, out);
    }
    Release(&stream);
    Release(&scaler);
    Release(&bitmap);
    return encoded;
  }

 private:
  bool EnsureFactory() {
    if (factory_ != nullptr) {
      return true;
    }
    return SUCCEEDED(CoCreateInstance(CLSID_WICImagingFactory, nullptr,
                                     CLSCTX_INPROC_SERVER,
                                     IID_PPV_ARGS(&factory_))) &&
           factory_ != nullptr;
  }

  bool EncodeToStream(IWICBitmapSource* source, IStream* stream, int width,
                      int height, int quality, std::vector<uint8_t>* out) {
    IWICBitmapEncoder* encoder = nullptr;
    IWICBitmapFrameEncode* frame = nullptr;
    IPropertyBag2* props = nullptr;
    bool ok = false;

    // JPEG 质量走编码器选项包（"ImageQuality"），IWICBitmapFrameEncode 上没有
    // SetQuality；属性必须在 frame->Initialize 之前写入。
    double quality_value = static_cast<double>(quality) / 100.0;
    if (quality_value < 0.0) quality_value = 0.0;
    if (quality_value > 1.0) quality_value = 1.0;

    HRESULT hr =
        factory_->CreateEncoder(GUID_ContainerFormatJpeg, nullptr, &encoder);
    if (SUCCEEDED(hr) && encoder != nullptr &&
        SUCCEEDED(encoder->Initialize(stream, WICBitmapEncoderNoCache)) &&
        SUCCEEDED(encoder->CreateNewFrame(&frame, &props)) && frame != nullptr) {
      if (props != nullptr) {
        PROPBAG2 option = {};
        option.pstrName = const_cast<LPOLESTR>(L"ImageQuality");
        VARIANT value;
        VariantInit(&value);
        value.vt = VT_R4;
        value.fltVal = static_cast<FLOAT>(quality_value);
        props->Write(1, &option, &value);
        VariantClear(&value);
      }
      if (SUCCEEDED(frame->Initialize(props)) &&
          SUCCEEDED(frame->SetSize(static_cast<UINT>(width),
                                   static_cast<UINT>(height)))) {
        WICPixelFormatGUID format = GUID_WICPixelFormat24bppBGR;
        if (SUCCEEDED(frame->SetPixelFormat(&format)) &&
            SUCCEEDED(frame->WriteSource(source, nullptr)) &&
            SUCCEEDED(frame->Commit()) && SUCCEEDED(encoder->Commit())) {
          ok = ReadStream(stream, out);
        }
      }
    }

    Release(&props);
    Release(&frame);
    Release(&encoder);
    return ok;
  }

  static bool ReadStream(IStream* stream, std::vector<uint8_t>* out) {
    STATSTG stat = {0};
    if (FAILED(stream->Stat(&stat, STATFLAG_NONAME))) {
      return false;
    }
    const ULONGLONG size = stat.cbSize.QuadPart;
    if (size == 0 || size > 64ULL * 1024ULL * 1024ULL) {
      return false;
    }
    HGLOBAL handle = nullptr;
    if (FAILED(GetHGlobalFromStream(stream, &handle)) || handle == nullptr) {
      return false;
    }
    const void* data = GlobalLock(handle);
    if (data == nullptr) {
      return false;
    }
    out->assign(static_cast<const uint8_t*>(data),
                static_cast<const uint8_t*>(data) + static_cast<size_t>(size));
    GlobalUnlock(handle);
    return true;
  }

  IWICImagingFactory* factory_ = nullptr;
};


}  // namespace mesh_capture
