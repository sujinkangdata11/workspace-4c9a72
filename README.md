# macOS tools

macOS용 개인 도구의 소스 코드와 빌드 자료입니다.


## 빌드

Apple Silicon Mac과 Xcode Command Line Tools가 필요합니다. 터미널에서 저장소를 받은 후 각 폴더에서 `./build.sh`를 실행하면 해당 폴더의 `build` 안에 앱이 생성됩니다. tool-a와 tool-b는 macOS 13 이상, tool-c는 macOS 14 이상을 대상으로 합니다. 앱은 임시 서명되어 있으므로 다른 Mac에서는 macOS 보안 설정에서 열기를 허용해야 할 수 있습니다.

```sh
cd apps/tool-a && ./build.sh
cd ../tool-b && ./build.sh
cd ../tool-c && ./build.sh
```

### 선택적 AI 모델

AI 모델 가중치와 Python 실행 환경은 용량 때문에 포함되어 있지 않습니다. 기본 배경 제거 방식은 추가 설치 없이 사용할 수 있습니다. AI 모델을 사용하려면 Python 3과 인터넷 연결을 준비하고 tool-c 폴더에서 다음 중 필요한 명령을 실행하세요.

```sh
./setup-ai.sh "$(find "$PWD/build" -maxdepth 1 -type d -name '*.app' -print -quit)" u2net
./setup-ai.sh "$(find "$PWD/build" -maxdepth 1 -type d -name '*.app' -print -quit)" birefnet-general
# 개인용 모델: 사용 조건을 확인한 후 설치
./setup-ai.sh "$(find "$PWD/build" -maxdepth 1 -type d -name '*.app' -print -quit)" bria-rmbg
```

모델은 [rembg 모델 배포처](https://github.com/danielgatis/rembg/releases/tag/v0.0.0)에서 내려받습니다. 각 모델에는 별도의 사용 조건이 적용됩니다. 특히 [BRIA RMBG 2.0](https://huggingface.co/briaai/RMBG-2.0)은 비상업적 사용 조건을 확인해야 합니다. 설치된 Python 환경은 이 Mac의 Python에 의존하므로 앱을 다른 Mac으로 옮긴 경우 그 Mac에서 다시 설치하세요.

사용자의 개인 작업 폴더와 이미지 출력물은 저장소에 포함하지 않았습니다. 앱에 내장된 템플릿은 앱 작동을 위해 포함했습니다.
