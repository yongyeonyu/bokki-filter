# MobileSAM (Core ML)

- Upstream: ChaoningZhang/MobileSAM (Apache License 2.0), https://github.com/ChaoningZhang/MobileSAM
- Core ML conversion: https://huggingface.co/mlboydaisuke/MobileSAM-CoreML (Apache License 2.0, by john-rocky)
- Files: `mobile_sam_encoder.mlpackage`, `mobile_sam_decoder.mlpackage`, `mobile_sam_prompt_encoder_weights.json`
- Fetched 2026-11-19, about 24 MB. Not modified. Run with `MLComputeUnits.all`, the setting the conversion was verified against.
- Used for "tap to choose a thing" in the cut-out. All processing happens on the device.
