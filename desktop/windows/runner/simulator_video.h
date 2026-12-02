#ifndef RUNNER_SIMULATOR_VIDEO_H_
#define RUNNER_SIMULATOR_VIDEO_H_

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/texture_registrar.h>

#include <memory>

#include "h264_decoder.h"

class SimulatorVideo {
 public:
  SimulatorVideo(flutter::BinaryMessenger* messenger,
                 flutter::TextureRegistrar* registrar);
  ~SimulatorVideo();

 private:
  struct Surface;
  void Close();
  void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
              flutter::MethodResult<flutter::EncodableValue>& result);

  flutter::TextureRegistrar* registrar_;
  flutter::MethodChannel<flutter::EncodableValue> channel_;
  std::unique_ptr<H264Decoder> decoder_;
  std::shared_ptr<Surface> surface_;
  int64_t id_ = -1;
  int64_t session_ = 0;
};

#endif  // RUNNER_SIMULATOR_VIDEO_H_
