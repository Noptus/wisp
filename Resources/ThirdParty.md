# Third-party notices and model licenses

WhisperMouse source is licensed under MIT. Dependencies and model files have separate terms. The app bundle contains the model manifests. The installer fetches the actual weights separately from the listed publishers.

## Software in the app

- [FluidAudio 0.18.7](https://github.com/FluidInference/FluidAudio/tree/a4a2679591e9c9c2fa73c417f60c5cdc1930bdfb) by Fluid Inference and contributors provides Core ML speech recognition. See the included [Apache License 2.0](Apache-2.0.txt). Swift Package Manager builds the upstream source with optional text normalization, TTS and diarization traits disabled.
- FluidAudio includes fastcluster by Daniel Müllner and Google Inc. See the included [copyright and license](fastcluster-LICENSE.md).
- macOS provides the Apple frameworks and on-device Vision text recognition. These are system components.

## Models downloaded separately

| Model and attribution | Artifact and terms |
|---|---|
| [NVIDIA Parakeet Realtime EOU 120M v1](https://huggingface.co/nvidia/parakeet_realtime_eou_120m-v1) | [Fluid Inference Core ML conversion](https://huggingface.co/FluidInference/parakeet-realtime-eou-120m-coreml/tree/40a23f4c0b333aa17ad8c0f2ea47ec2347f2f355/160ms), 160 ms variant. [NVIDIA Open Model License](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/) |
| [NVIDIA Parakeet TDT 0.6B v3](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v3) | [Fluid Inference Core ML conversion](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v3-coreml/tree/7dd20fe6b1797d35f5e3307e8b1732d9a178edfe). [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/) |
| Benchmark comparison only · [NVIDIA Parakeet TDT 0.6B v2](https://huggingface.co/nvidia/parakeet-tdt-0.6b-v2) | [Fluid Inference Core ML conversion](https://huggingface.co/FluidInference/parakeet-tdt-0.6b-v2-coreml/tree/ee09c569f73759e6d44c9bd16766f477b2b36d39). [Creative Commons Attribution 4.0 International](https://creativecommons.org/licenses/by/4.0/) |
| [inclusionAI UI-Venus 1.5 2B](https://huggingface.co/inclusionAI/UI-Venus-1.5-2B) | Optional [MLX Community 6-bit conversion](https://huggingface.co/mlx-community/UI-Venus-1.5-2B-6bit/tree/95e3994ac9d74fe047cf44c072f6569db62856e7). [Apache License 2.0](Apache-2.0.txt). See the [UI-Venus 1.5 technical report](https://arxiv.org/abs/2602.09082). |

WhisperMouse uses selected files unchanged from these conversions. Attribution does not imply endorsement.

**Parakeet Realtime EOU notice**

Licensed by NVIDIA Corporation under the NVIDIA Open Model License

Anyone distributing NVIDIA model files should review section 2 of the [agreement](https://www.nvidia.com/en-us/agreements/enterprise-software/nvidia-open-model-license/). For Realtime EOU, include the agreement and a separate Notice text file with the attribution above. Keep the TDT model credits, license links and description of any changes with redistributed CC BY artifacts.

## Optional vision runtime

The vision installer creates an isolated Python environment. [MLX-VLM](https://github.com/Blaizzy/mlx-vlm) by Prince Canuma and contributors uses the [MIT license](https://github.com/Blaizzy/mlx-vlm/blob/main/LICENSE). [MLX](https://github.com/ml-explore/mlx) is an Apple machine learning framework under the [MIT license](https://github.com/ml-explore/mlx/blob/main/LICENSE). Each package, including Pillow and Transformers, retains its own terms in the installed environment. Review these before redistributing any environment.
