/// Pinned model specification for Zephyr's default on-device model.
///
/// Verified against the Hugging Face API for
/// `litert-community/gemma-4-E2B-it-litert-lm` at commit
/// `c6a1202a829ddd234650c1adaebfa7215c935c8b`.
class ModelSpec {
  const ModelSpec({
    required this.id,
    required this.displayName,
    required this.fileName,
    required this.downloadUrl,
    required this.sizeBytes,
    required this.sha256,
    this.defaultContextTokens = 4096,
    this.recommendedMinRamBytes = 8 * 1024 * 1024 * 1024,
    this.absoluteMinRamBytes = 6 * 1024 * 1024 * 1024,
    this.extraDiskHeadroomBytes = 512 * 1024 * 1024,
  });

  final String id;
  final String displayName;
  final String fileName;
  final String downloadUrl;
  final int sizeBytes;
  final String sha256;
  final int defaultContextTokens;
  final int recommendedMinRamBytes;
  final int absoluteMinRamBytes;
  final int extraDiskHeadroomBytes;

  int get requiredFreeDiskBytes => sizeBytes + extraDiskHeadroomBytes;

  double get sizeGb => sizeBytes / 1000000000;

  static const ModelSpec gemma4E2bIt = ModelSpec(
    id: 'gemma-4-e2b-it',
    displayName: 'Gemma 4 E2B (it, LiteRT-LM)',
    fileName: 'gemma-4-E2B-it.litertlm',
    downloadUrl:
        'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/c6a1202a829ddd234650c1adaebfa7215c935c8b/gemma-4-E2B-it.litertlm',
    sizeBytes: 2481831936,
    sha256: '3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415',
  );
}
