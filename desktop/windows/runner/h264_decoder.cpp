#include "h264_decoder.h"

#include <codecapi.h>
#include <mfapi.h>
#include <mferror.h>
#include <wmcodecdsp.h>

#include <algorithm>
#include <cstring>

using Microsoft::WRL::ComPtr;

H264Decoder::~H264Decoder() {
  decoder_.Reset();
  if (started_) MFShutdown();
}

HRESULT H264Decoder::Start(uint32_t fps) {
  HRESULT hr = MFStartup(MF_VERSION);
  if (FAILED(hr)) return hr;
  started_ = true;
  hr = CoCreateInstance(CLSID_CMSH264DecoderMFT, nullptr, CLSCTX_INPROC_SERVER,
                        IID_PPV_ARGS(decoder_.GetAddressOf()));
  if (FAILED(hr)) return hr;

  ComPtr<IMFAttributes> attributes;
  if (SUCCEEDED(decoder_->GetAttributes(&attributes))) {
    attributes->SetUINT32(CODECAPI_AVLowLatencyMode, TRUE);
    attributes->SetUINT32(CODECAPI_AVDecNumWorkerThreads, 1);
  }
  ComPtr<IMFMediaType> type;
  hr = MFCreateMediaType(&type);
  if (SUCCEEDED(hr)) hr = type->SetGUID(MF_MT_MAJOR_TYPE, MFMediaType_Video);
  if (SUCCEEDED(hr)) hr = type->SetGUID(MF_MT_SUBTYPE, MFVideoFormat_H264);
  if (SUCCEEDED(hr)) hr = MFSetAttributeRatio(type.Get(), MF_MT_FRAME_RATE, fps, 1);
  if (SUCCEEDED(hr)) hr = type->SetUINT32(MF_MT_VIDEO_NO_FRAME_ORDERING, TRUE);
  if (SUCCEEDED(hr)) hr = decoder_->SetInputType(0, type.Get(), 0);
  if (SUCCEEDED(hr)) hr = ConfigureOutput();
  if (SUCCEEDED(hr)) {
    hr = decoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_BEGIN_STREAMING, 0);
  }
  if (SUCCEEDED(hr)) {
    hr = decoder_->ProcessMessage(MFT_MESSAGE_NOTIFY_START_OF_STREAM, 0);
  }
  duration_ = 10000000 / fps;
  return hr;
}

HRESULT H264Decoder::ConfigureOutput() {
  ComPtr<IMFMediaType> type;
  for (DWORD index = 0;; ++index) {
    HRESULT hr = decoder_->GetOutputAvailableType(0, index, &type);
    if (FAILED(hr)) return hr;
    GUID subtype;
    if (SUCCEEDED(type->GetGUID(MF_MT_SUBTYPE, &subtype)) &&
        subtype == MFVideoFormat_NV12) {
      break;
    }
    type.Reset();
  }
  HRESULT hr = decoder_->SetOutputType(0, type.Get(), 0);
  if (FAILED(hr)) return hr;
  hr = MFGetAttributeSize(type.Get(), MF_MT_FRAME_SIZE, &width_, &height_);
  if (FAILED(hr)) return hr;
  if (width_ == 0 || height_ == 0 || width_ > 4096 || height_ > 4096 ||
      (width_ & 1) || (height_ & 1)) {
    return MF_E_INVALIDMEDIATYPE;
  }

  picture_ = {0, 0, static_cast<LONG>(width_), static_cast<LONG>(height_)};
  MFVideoArea aperture = {};
  UINT32 aperture_size = 0;
  if (SUCCEEDED(type->GetBlob(MF_MT_MINIMUM_DISPLAY_APERTURE,
                             reinterpret_cast<UINT8*>(&aperture),
                             sizeof(aperture), &aperture_size)) &&
      aperture_size == sizeof(aperture) &&
      aperture.OffsetX.value >= 0 && aperture.OffsetY.value >= 0 &&
      aperture.Area.cx > 0 && aperture.Area.cy > 0 &&
      aperture.OffsetX.value + aperture.Area.cx <= picture_.right &&
      aperture.OffsetY.value + aperture.Area.cy <= picture_.bottom) {
    picture_ = {aperture.OffsetX.value, aperture.OffsetY.value,
                aperture.OffsetX.value + aperture.Area.cx,
                aperture.OffsetY.value + aperture.Area.cy};
  }
  return decoder_->GetOutputStreamInfo(0, &output_info_);
}

HRESULT H264Decoder::Decode(const std::vector<uint8_t>& packet,
                           std::shared_ptr<SimulatorFrame>& frame) {
  if (packet.empty() || packet.size() > 4 * 1024 * 1024) return E_INVALIDARG;
  const auto size = static_cast<DWORD>(packet.size());
  ComPtr<IMFMediaBuffer> buffer;
  HRESULT hr = MFCreateMemoryBuffer(size, &buffer);
  if (FAILED(hr)) return hr;
  BYTE* bytes = nullptr;
  hr = buffer->Lock(&bytes, nullptr, nullptr);
  if (FAILED(hr)) return hr;
  std::memcpy(bytes, packet.data(), size);
  buffer->Unlock();
  hr = buffer->SetCurrentLength(size);
  ComPtr<IMFSample> sample;
  if (SUCCEEDED(hr)) hr = MFCreateSample(&sample);
  if (SUCCEEDED(hr)) hr = sample->AddBuffer(buffer.Get());
  if (SUCCEEDED(hr)) hr = sample->SetSampleTime(timestamp_);
  if (SUCCEEDED(hr)) hr = sample->SetSampleDuration(duration_);
  if (FAILED(hr)) return hr;
  timestamp_ += duration_;

  hr = decoder_->ProcessInput(0, sample.Get(), 0);
  if (hr == MF_E_NOTACCEPTING) {
    hr = Drain(frame);
    if (FAILED(hr)) return hr;
    hr = decoder_->ProcessInput(0, sample.Get(), 0);
  }
  return SUCCEEDED(hr) ? Drain(frame) : hr;
}

HRESULT H264Decoder::Drain(std::shared_ptr<SimulatorFrame>& frame) {
  while (true) {
    ComPtr<IMFSample> supplied;
    if (!(output_info_.dwFlags & MFT_OUTPUT_STREAM_PROVIDES_SAMPLES)) {
      ComPtr<IMFMediaBuffer> buffer;
      const auto size = output_info_.cbSize;
      const auto alignment = output_info_.cbAlignment;
      HRESULT hr = alignment > 1
                       ? MFCreateAlignedMemoryBuffer(size, alignment - 1, &buffer)
                       : MFCreateMemoryBuffer(size, &buffer);
      if (SUCCEEDED(hr)) hr = MFCreateSample(&supplied);
      if (SUCCEEDED(hr)) hr = supplied->AddBuffer(buffer.Get());
      if (FAILED(hr)) return hr;
    }
    MFT_OUTPUT_DATA_BUFFER output = {};
    output.pSample = supplied.Get();
    DWORD status = 0;
    HRESULT hr = decoder_->ProcessOutput(0, 1, &output, &status);
    ComPtr<IMFSample> sample;
    if (output.pSample != supplied.Get()) sample.Attach(output.pSample);
    if (output.pEvents) output.pEvents->Release();
    if (hr == MF_E_TRANSFORM_NEED_MORE_INPUT) return S_OK;
    if (hr == MF_E_TRANSFORM_STREAM_CHANGE) {
      hr = ConfigureOutput();
      if (FAILED(hr)) return hr;
      continue;
    }
    if (FAILED(hr)) return hr;
    if (output.pSample) {
      hr = CopyFrame(output.pSample, frame);
      if (FAILED(hr)) return hr;
    }
  }
}

HRESULT H264Decoder::CopyFrame(IMFSample* sample,
                              std::shared_ptr<SimulatorFrame>& frame) {
  ComPtr<IMFMediaBuffer> buffer;
  HRESULT hr = sample->ConvertToContiguousBuffer(&buffer);
  if (FAILED(hr)) return hr;
  ComPtr<IMF2DBuffer> surface;
  const size_t pixels = static_cast<size_t>(width_) * height_;
  const auto length = static_cast<DWORD>(pixels + pixels / 2);
  std::vector<uint8_t> packed;
  BYTE* bytes = nullptr;
  bool locked = false;
  if (SUCCEEDED(buffer.As(&surface))) {
    packed.resize(length);
    hr = surface->ContiguousCopyTo(packed.data(), length);
    if (FAILED(hr)) return hr;
    bytes = packed.data();
  } else {
    DWORD available = 0;
    hr = buffer->Lock(&bytes, nullptr, &available);
    if (FAILED(hr)) return hr;
    locked = true;
    if (available < length) {
      buffer->Unlock();
      return MF_E_BUFFERTOOSMALL;
    }
  }

  auto converted = std::make_shared<SimulatorFrame>();
  converted->width = picture_.right - picture_.left;
  converted->height = picture_.bottom - picture_.top;
  converted->rgba.resize(static_cast<size_t>(converted->width) *
                         converted->height * 4);
  const auto color = [](int value) {
    return static_cast<uint8_t>(std::clamp((value + 128) >> 8, 0, 255));
  };
  const BYTE* chroma = bytes + pixels;
  auto* rgba = converted->rgba.data();
  for (auto row = picture_.top; row < picture_.bottom; ++row) {
    const BYTE* y = bytes + row * width_;
    const BYTE* uv = chroma + (row / 2) * width_;
    for (auto x = picture_.left; x < picture_.right; ++x) {
      const int luma = 298 * std::max(0, static_cast<int>(y[x]) - 16);
      const int u = uv[x & ~1u] - 128;
      const int v = uv[x | 1u] - 128;
      *rgba++ = color(luma + 459 * v);
      *rgba++ = color(luma - 55 * u - 136 * v);
      *rgba++ = color(luma + 541 * u);
      *rgba++ = 255;
    }
  }
  if (locked) buffer->Unlock();
  frame = std::move(converted);
  return S_OK;
}
