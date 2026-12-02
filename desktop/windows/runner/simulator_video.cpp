#include "simulator_video.h"

#include <flutter/standard_method_codec.h>

#include <mutex>
#include <string>

using flutter::EncodableList;
using flutter::EncodableValue;

namespace {
struct RasterFrame {
  std::shared_ptr<SimulatorFrame> frame;
  FlutterDesktopPixelBuffer buffer = {};
};
}  // namespace

struct SimulatorVideo::Surface {
  Surface() : texture(flutter::PixelBufferTexture(
      [this](size_t, size_t) -> const FlutterDesktopPixelBuffer* {
        auto frame = Latest();
        if (!frame) return nullptr;
        auto* raster = new RasterFrame{std::move(frame)};
        raster->buffer.buffer = raster->frame->rgba.data();
        raster->buffer.width = raster->frame->width;
        raster->buffer.height = raster->frame->height;
        raster->buffer.release_context = raster;
        raster->buffer.release_callback = [](void* context) {
          delete static_cast<RasterFrame*>(context);
        };
        return &raster->buffer;
      })) {}

  std::shared_ptr<SimulatorFrame> Latest() {
    std::lock_guard<std::mutex> lock(mutex);
    return latest;
  }

  std::mutex mutex;
  std::shared_ptr<SimulatorFrame> latest;
  flutter::TextureVariant texture;
};

SimulatorVideo::SimulatorVideo(flutter::BinaryMessenger* messenger,
                               flutter::TextureRegistrar* registrar)
    : registrar_(registrar),
      channel_(messenger, "pomecode/simulator_video",
               &flutter::StandardMethodCodec::GetInstance()) {
  channel_.SetMethodCallHandler([this](const auto& call, auto result) {
    Handle(call, *result);
  });
}

SimulatorVideo::~SimulatorVideo() {
  channel_.SetMethodCallHandler(nullptr);
  Close();
}

void SimulatorVideo::Close() {
  if (surface_) {
    // Flutter's raster thread can still have a pending texture callback.
    registrar_->UnregisterTexture(id_, [surface = std::move(surface_)] {});
  }
  id_ = -1;
  decoder_.reset();
}

void SimulatorVideo::Handle(const flutter::MethodCall<EncodableValue>& call,
                            flutter::MethodResult<EncodableValue>& result) {
  const auto& method = call.method_name();
  const auto* arguments = call.arguments();
  if (method == "open") {
    const auto* fps = arguments ? std::get_if<int32_t>(arguments) : nullptr;
    if (!fps || (*fps != 30 && *fps != 60)) {
      result.Error("fps", "Select 30 or 60 FPS.");
      return;
    }
    Close();
    auto decoder = std::make_unique<H264Decoder>();
    const HRESULT hr = decoder->Start(static_cast<uint32_t>(*fps));
    if (FAILED(hr)) {
      result.Error("h264_init", "Windows H.264 decoder unavailable",
                   EncodableValue(static_cast<int32_t>(hr)));
      return;
    }
    auto surface = std::make_shared<Surface>();
    id_ = registrar_->RegisterTexture(&surface->texture);
    if (id_ < 0) {
      result.Error("texture", "Could not create Simulator video texture.");
      return;
    }
    surface_ = std::move(surface);
    decoder_ = std::move(decoder);
    result.Success(EncodableValue(EncodableList{
        EncodableValue(++session_), EncodableValue(id_)}));
    return;
  }

  const auto* args = arguments ? std::get_if<EncodableList>(arguments) : nullptr;
  if (!args || args->empty() || !decoder_) {
    result.Success();
    return;
  }
  if ((!std::holds_alternative<int32_t>((*args)[0]) &&
       !std::holds_alternative<int64_t>((*args)[0])) ||
      (*args)[0].LongValue() != session_) {
    result.Success();
    return;
  }

  if (method == "push") {
    const auto* packet =
        args->size() == 2 ? std::get_if<std::vector<uint8_t>>(&(*args)[1]) : nullptr;
    if (!packet) {
      result.Error("packet", "Missing H.264 access unit.");
      return;
    }
    std::shared_ptr<SimulatorFrame> frame;
    const HRESULT hr = decoder_->Decode(*packet, frame);
    if (FAILED(hr)) {
      result.Error("h264_decode", "Could not decode Simulator H.264",
                   EncodableValue(static_cast<int32_t>(hr)));
      return;
    }
    if (!frame) {
      result.Success();
      return;
    }
    {
      std::lock_guard<std::mutex> lock(surface_->mutex);
      surface_->latest = frame;
    }
    registrar_->MarkTextureFrameAvailable(id_);
    result.Success(EncodableValue(EncodableList{
        EncodableValue(static_cast<int32_t>(frame->width)),
        EncodableValue(static_cast<int32_t>(frame->height))}));
  } else if (method == "snapshot") {
    auto frame = surface_->Latest();
    if (!frame) {
      result.Success();
      return;
    }
    result.Success(EncodableValue(EncodableList{
        EncodableValue(static_cast<int32_t>(frame->width)),
        EncodableValue(static_cast<int32_t>(frame->height)),
        EncodableValue(frame->rgba)}));
  } else if (method == "close") {
    Close();
    result.Success();
  } else {
    result.NotImplemented();
  }
}
