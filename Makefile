# SPDX-License-Identifier: MIT
.PHONY: build test media all license package
build test media all license package:
	bash tools/checks.sh $@
