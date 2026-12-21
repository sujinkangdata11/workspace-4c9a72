<div align="center">

<img src="docs/assets/banner.svg" alt="A small collection of macOS tools" width="100%">

이미지 선택부터 디자인 미리보기, 일괄 처리까지.<br>
세 가지 macOS 도구를 한곳에서 관리하는 개인 프로젝트입니다.

**Apple Silicon** · **Swift / Objective-C** · **로컬 중심 작업**

[도구 살펴보기](#도구-살펴보기) · [시작하기](#시작하기) · [사용 안내](#사용-안내) · [문제 제보](#문제-제보)

</div>

> **권리 안내** · 프로젝트 소유자의 허락 없는 상업적 이용과 재배포는 허용되지 않습니다. OpenAI의 프로그램 신청 심사에 필요한 사용은 예외로 허용합니다. 자세한 내용은 [권리 및 사용 안내](RIGHTS.md)를 확인해 주세요.

## 도구 살펴보기

| 폴더 | 용도 | 주요 기능 | 요구 사항 |
| --- | --- | --- | --- |
| [tool-a](docs/tool-a.md) | 이미지 선별 | 이미지 비교, 선택·보류, 컬렉션 관리 | macOS 13 이상 |
| [tool-b](docs/tool-b.md) | 디자인 미리보기 | 템플릿, 이미지·텍스트 레이어, PNG와 영상 저장 | macOS 13 이상 |
| [tool-c](docs/tool-c.md) | 이미지 일괄 처리 | 배경 제거, 크기 조정, 하위 폴더 구조 유지 | macOS 14 이상 |

세 도구 모두 Apple Silicon Mac을 대상으로 빌드합니다. 이 저장소에는 **소스와 빌드 자료**가 들어 있으며, 바로 실행할 수 있는 설치 파일은 제공하지 않습니다.

## 시작하기

1. Apple Silicon Mac에서 Xcode Command Line Tools를 설치합니다.

   ```sh
   xcode-select --install
   ```

2. 저장소를 복제합니다.

   ```sh
   git clone https://github.com/sujinkangdata11/workspace-4c9a72.git
   cd workspace-4c9a72
   ```

3. 원하는 도구를 빌드합니다. 아래 명령은 각각 **저장소 최상위 폴더**에서 실행합니다.

   ```sh
   ./apps/tool-a/build.sh
   ./apps/tool-b/build.sh
   ./apps/tool-c/build.sh
   ```

이 빌드 안내는 프로젝트 소유자 또는 별도로 사용 허가를 받은 사람을 위한 것입니다. 빌드가 끝나면 해당 도구 폴더의 `build` 안에 `.app`이 생성됩니다. 앱에는 임시 서명이 적용되므로 다른 Mac에서 열 때 macOS가 확인을 요청할 수 있습니다.

## 사용 안내

- [tool-a — 이미지 선별하기](docs/tool-a.md)
- [tool-b — 디자인 미리보기 만들기](docs/tool-b.md)
- [tool-c — 폴더와 이미지 일괄 처리하기](docs/tool-c.md)
- [선택적 AI 모델 설치하기](docs/tool-c.md#선택적-ai-모델)

이미지 처리에 사용되는 대용량 AI 모델과 Python 실행 환경은 저장소에 포함하지 않았습니다. tool-c에서 기본 배경 제거 방식을 이용하거나 필요한 모델을 별도로 설치할 수 있습니다.

## 폴더 구성

```text
apps/
  tool-a/            이미지 선별 도구
  tool-b/            디자인 미리보기 도구와 내장 템플릿
  tool-c/            이미지 일괄 처리 도구
docs/                도구별 사용 안내
.github/             문제 제보 양식
```

사용자의 개인 작업 폴더와 생성된 출력물은 포함하지 않았습니다. 내장 템플릿은 해당 도구의 작동을 위해 포함했습니다.

## 문제 제보

GitHub의 [이슈](../../issues)를 통해 문제나 개선 아이디어를 남길 수 있습니다. 오류가 발생했다면 사용한 macOS 버전, 실행한 도구, 재현 순서를 함께 적어 주세요. **이슈는 공개**되므로 개인 이미지나 경로 등 공유하고 싶지 않은 정보는 제외해 주세요.

## 라이선스와 외부 모델

프로젝트 소유자가 권리를 보유한 코드와 자료는 [권리 및 사용 안내](RIGHTS.md)에 따라 권리가 유보되어 있습니다. 외부 AI 모델의 사용 및 배포에는 각 모델의 별도 조건이 적용됩니다. 자세한 내용은 [tool-c 안내](docs/tool-c.md#선택적-ai-모델)를 참고하세요.
