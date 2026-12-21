#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
app="${1:-$PWD/build/Clipart Studio.app}"
model="${2:-u2net}"
case "$model" in
  u2net) url="https://github.com/danielgatis/rembg/releases/download/v0.0.0/u2net.onnx" ;;
  birefnet-general) url="https://github.com/danielgatis/rembg/releases/download/v0.0.0/BiRefNet-general-epoch_244.onnx" ;;
  bria-rmbg) url="https://github.com/danielgatis/rembg/releases/download/v0.0.0/bria-rmbg-2.0.onnx" ;;
  *) echo "Unknown model: $model" >&2; exit 1 ;;
esac
[[ -d "$app/Contents" ]] || { echo "Build the app first." >&2; exit 1; }
ai="$app/Contents/Resources/AI"
mkdir -p "$ai/models"
if [[ ! -x "$ai/runtime/bin/python3" ]]; then python3 -m venv "$ai/runtime"; fi
"$ai/runtime/bin/python3" -m pip install numpy onnxruntime Pillow
cp model_worker.py "$ai/model_worker.py"
curl --fail --location --retry 3 "$url" -o "$ai/models/$model.onnx"
codesign --force --deep --sign - "$app"
echo "Installed: $model"
