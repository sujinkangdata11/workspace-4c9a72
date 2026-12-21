# tool-c · 이미지 일괄 처리

[← 전체 도구 보기](../README.md)

폴더 또는 이미지 파일을 선택해 배경 제거와 크기 조정을 적용하고 PNG로 저장하는 macOS 도구입니다.

## 시작하기

저장소 최상위 폴더에서 실행합니다.

```sh
./apps/tool-c/build.sh
open apps/tool-c/build/*.app
```

Apple Silicon Mac과 macOS 14 이상이 필요합니다.

## 기본 사용 순서

1. 폴더 또는 이미지 파일을 선택합니다. 여러 파일을 선택할 때는 같은 폴더에 있어야 합니다.
2. **자동 배경 제거**와 **가로 3000px · 300dpi** 옵션을 확인합니다. 두 옵션은 기본적으로 켜져 있으며 각각 끌 수 있습니다.
3. 배경 제거를 사용할 경우 원하는 모델을 선택합니다. 기본 방식은 추가 모델 설치 없이 사용할 수 있습니다.
4. 처리를 시작하고 진행 기록과 결과를 확인합니다.

폴더를 선택하면 하위 폴더 구조를 유지해 `output` 안의 실행 시각별 폴더에 저장합니다. 원본 파일은 보존되며, 같은 이름이 충돌하는 경우 구분할 수 있도록 결과 파일명에 원래 확장자를 덧붙입니다. 이미지 파일을 직접 선택하면 해당 파일이 있는 폴더의 `output`에 저장합니다.

크기 변환을 끄면 원본 픽셀 크기와 해상도를 유지합니다. 자동 배경 제거 결과는 이미지에 따라 달라질 수 있으므로 결과를 확인해 주세요.

## 선택적 AI 모델

대용량 모델과 Python 환경은 포함되어 있지 않습니다. 모델을 설치하려면 먼저 앱을 빌드하고 Python 3과 인터넷 연결을 준비하세요. 아래 명령은 저장소 최상위 폴더에서 실행합니다.

```sh
cd apps/tool-c
./setup-ai.sh                           # U²-Net
./setup-ai.sh "$(find "$PWD/build" -maxdepth 1 -type d -name '*.app' -print -quit)" birefnet-general

# 사용 조건을 확인한 경우에만 실행
./setup-ai.sh "$(find "$PWD/build" -maxdepth 1 -type d -name '*.app' -print -quit)" bria-rmbg
```

모델은 [rembg 모델 배포처](https://github.com/danielgatis/rembg/releases/tag/v0.0.0)에서 내려받습니다. 각 모델의 사용 조건을 확인하세요. 특히 [BRIA RMBG 2.0](https://huggingface.co/briaai/RMBG-2.0)은 별도의 비상업적 사용 조건이 있습니다. Python 환경은 설치한 Mac에 의존하므로 앱을 다른 Mac으로 옮기면 그곳에서 다시 설치해야 합니다.
