# lume_stock 常用任务入口。
# lume-core 指标口径在 lume_scripts/*.lume，改脚本不用动 Dart；
# 数据从 stock-analyzer 库抽取打包到 assets/data（tool/bundle_stock_data.py）。
# 因此把「数据打包 + 脚本工具链」与「Flutter 构建」分开成独立目标。

FLUTTER ?= flutter
DART ?= dart

# lume-core 二进制（缺省 ~/.local/bin/lume-core）。
LUME_CORE ?= $(HOME)/.local/bin/lume-core

# stock-analyzer 数据源（stock_analysis.db + asset_snapshot.db）。
STOCK_ANALYZER ?= ../../../invest-kit/apps/stock-analyzer

.DEFAULT_GOAL := help

.PHONY: help data setup analyze format format-check test \
        run build-apk build-apk-release lume-android lume-no-apk \
        lume-check clean doctor outdated check ci all

help: ## 显示帮助（默认目标）
	@grep -E '^[a-zA-Z0-9_-]+:.*## ' $(MAKEFILE_LIST) | sort | \
		awk 'BEGIN {FS = ":.*## "}; {printf "  \033[36m%-16s\033[0m %s\n", $$1, $$2}'

data: ## 从 stock-analyzer 库抽取样本打包到 assets/data
	python3 tool/bundle_stock_data.py

data-pit: ## 从 stock_klines.db 抽取 PIT 近似宽池（近 3 年）打包到 assets/data/pit.json
	python3 tool/bundle_pit_data.py

setup: ## 安装/刷新依赖（pubspec 变更后执行）
	$(FLUTTER) pub get

analyze: ## 静态分析
	$(FLUTTER) analyze

format: ## 格式化 lib 与 test
	$(DART) format lib test

format-check: ## 检查格式但不修改（CI 用）
	$(DART) format --output=none --set-exit-if-changed lib test

test: ## 全量测试（lume 端到端在缺二进制时自动跳过）
	$(FLUTTER) test

lume-check: ## lume 脚本语法检查（缺 lume-core 时宽松跳过）
	@if [ ! -x "$(LUME_CORE)" ]; then \
		echo "lume-core 不存在（$(LUME_CORE)），跳过脚本检查"; \
	elif [ -z "$$(ls lume_scripts/*.lume 2>/dev/null)" ]; then \
		echo "无 lume 脚本"; \
	else \
		for s in lume_scripts/*.lume; do \
			$(LUME_CORE) --check $$s >/dev/null 2>&1 \
				|| { echo "FAIL: $$s"; exit 1; }; \
			echo "OK: $$s"; \
		done; \
	fi

build: ## 构建 macOS debug 产物（本地开发验证）
	$(FLUTTER) build macos --debug

run: ## 在 macOS 上运行（本地开发验证）
	$(FLUTTER) run -d macos

build-apk: ## 构建 Android debug APK（需先 lume-android 放置 liblume.so）
	$(FLUTTER) build apk --debug

# versionCode：pubspec 里的 `+1` 是写死的，发版不递增的话 Android 会认为
# "不是更新"而拒绝覆盖安装。这里用提交数兜底；也可 make ... BUILD=42 显式指定。
BUILD ?= $(shell git rev-list --count HEAD)

build-apk-release: ## 构建 release APK（按 ABI 拆分，versionCode 取提交数）
	$(FLUTTER) build apk --release --build-number=$(BUILD) --split-per-abi

lume-android: ## 交叉编译 lume-core 三 ABI、放进 jniLibs 并重建 debug APK
	bash tool/build_lume_android.sh

lume-no-apk: ## 只交叉编译并放置 jniLibs，不重建 APK
	bash tool/build_lume_android.sh --no-apk

clean: ## 清理构建与依赖缓存
	$(FLUTTER) clean

doctor: ## 检查 Flutter 环境
	$(FLUTTER) doctor

outdated: ## 查看依赖可升级项
	$(FLUTTER) pub outdated

bundle-keygen: ## 生成打包签名密钥（私钥写 ~/.lume-stock/，不入库；公钥 pin 到 bundle_verifier.dart）
	$(DART) run tool/sign_bundle.dart keygen

bundle-sign: ## 用签名私钥签 lume_scripts + assets/data 清单（assets/bundle-manifest.{json,sig}）
	$(DART) run tool/sign_bundle.dart sign

bundle-verify: ## 端侧同款验签：清单签名 + 每个打包文件 sha256（需先 make data）
	$(DART) run tool/sign_bundle.dart verify

cert-pin: ## 打印 APK 签名证书 SHA-256（debug keystore；用于 pinnedApkCertSha256）
	@keytool -list -v -keystore "$${KEYSTORE:-$$HOME/.android/debug.keystore}" \
		-storepass "$${STOREPASS:-android}" -alias "$${KEY_ALIAS:-androiddebugkey}" 2>/dev/null \
		| awk '/SHA256:/{gsub(":",""); print tolower($$2); exit}'

verify-apk: ## 校验 release APK：签名证书 = pin + 包内脚本/数据/原生引擎与签名清单一致
	python3 tool/verify_apk.py build/app/outputs/flutter-apk/app-release.apk

cert-pin-release: ## 打印 release keystore 的证书 SHA-256（读 ~/.lume-stock/release.keystore.properties）
	@set -a; . "$${LUME_KEYSTORE_PROPS:-$$HOME/.lume-stock/release.keystore.properties}"; set +a; \
	keytool -list -v -keystore "$$storeFile" -storepass "$$storePassword" -alias "$$keyAlias" 2>/dev/null \
		| awk '/SHA256:/{gsub(":",""); print tolower($$2); exit}'

bundle-sign-dev: ## 本地开发：生成开发密钥并重签清单（pin 用 --dart-define=LUME_BUNDLE_PUBKEY 覆盖）
	@mkdir -p build
	@$(DART) run tool/sign_bundle.dart keygen --key build/dev-bundle.key --key-id dev-local | tee build/dev-bundle.txt | grep -A1 "public key"
	@$(DART) run tool/sign_bundle.dart sign --key build/dev-bundle.key
	@echo ""
	@echo "Run with: flutter run --dart-define=LUME_BUNDLE_PUBKEY=$$(grep -o '[A-Za-z0-9+/=]\\{43\\}=\\{0,2\\}' build/dev-bundle.txt | tail -1)"

check: format-check analyze test lume-check ## 提交前检查：格式 + 分析 + 全量测试 + lume 脚本

ci: check ## CI 入口，等价于 check

all: data check build ## 数据打包 + check + 构建 macOS debug
