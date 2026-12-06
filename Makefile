PY ?= python3
LLVM_CLANG ?=

.PHONY: all check ptx env versions clean help

all: check

versions:         ## 打印本仓库钉住的版本契约
	@$(PY) -c "import sys; sys.path.insert(0, 'tests'); import test_ptx_lint as t; \
print(f'  PTX ISA   .version {t.PINNED_VERSION}'); \
print(f'  target    .target {t.PINNED_TARGET}'); \
print('  toolchain CUDA 12.6 (nvidia/cuda:12.6.3-devel-ubuntu22.04)'); \
print('  docs      docs/00-versions.md')"

check:            ## 静态校验所有 PTX 示例（本机可跑）
	$(PY) -m unittest discover -s tests -v

ptx:              ## 把 examples/*.cu 编成 build/*.ptx（需要 brew llvm）
	LLVM_CLANG="$(LLVM_CLANG)" ./tools/gen-ptx.sh

env:              ## 探测工具链
	./tools/check-env.sh

clean:
	rm -rf build && mkdir -p build

help:
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN{FS=":.*?## "}{printf "  %-8s %s\n", $$1, $$2}'
