#ifndef RUNNER_H264_DECODER_H_
#define RUNNER_H264_DECODER_H_

#include <windows.h>
#include <mftransform.h>
#include <wrl/client.h>

#include <cstdint>
#include <memory>
#include <vector>

struct SimulatorFrame {
  uint32_t width;
  uint32_t height;
  std::vector<uint8_t> rgba;
};

class H264Decoder {
 public:
  ~H264Decoder();
  HRESULT Start(uint32_t fps);
  HRESULT Decode(const std::vector<uint8_t>& packet,
                 std::shared_ptr<SimulatorFrame>& frame);

 private:
  HRESULT ConfigureOutput();
  HRESULT Drain(std::shared_ptr<SimulatorFrame>& frame);
  HRESULT CopyFrame(IMFSample* sample, std::shared_ptr<SimulatorFrame>& frame);

  Microsoft::WRL::ComPtr<IMFTransform> decoder_;
  MFT_OUTPUT_STREAM_INFO output_info_ = {};
  uint32_t width_ = 0;
  uint32_t height_ = 0;
  RECT picture_ = {};
  LONGLONG duration_ = 0;
  LONGLONG timestamp_ = 0;
  bool started_ = false;
};

#endif  // RUNNER_H264_DECODER_H_
