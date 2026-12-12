# Convenience targets. The real work is in scripts/ and tools/.
.PHONY: help explore explore-full explorer-html status status-v status-run status-quick test sw-test sw-clean

help:
	@echo "make explore        open the Signal Explorer (live RTL, http://127.0.0.1:8730)"
	@echo "make explore-full   same, straight into full-page mode"
	@echo "make explorer-html  write build/explorer.html (self-contained snapshot)"
	@echo "make status         which blocks are done (from the last test run)"
	@echo "make status-v       same, with testbenches, parents and TODO markers"
	@echo "make status-run     run all tests (scripts/run_tests.sh), then show status"
	@echo "make status-quick   run testbenches only (NO_PROGRAMS=1), then show status"
	@echo "make test           scripts/run_tests.sh"
	@echo "make sw-test        self-checking asm + C tests on the CPU (T=filter, e.g. T=alu)"
	@echo "make sw-clean       remove build/sw_tests"

explore:
	@python3 tools/explorer/serve.py

explore-full:
	@python3 tools/explorer/serve.py --full

explorer-html:
	@mkdir -p build && python3 tools/explorer/serve.py --bundle build/explorer.html

status:
	@python3 tools/status.py || true

status-v:
	@python3 tools/status.py -v || true

status-run:
	@python3 tools/status.py --run

status-quick:
	@python3 tools/status.py --quick

test:
	@scripts/run_tests.sh

sw-test:
	@scripts/sw_tests.sh $(T)

sw-clean:
	@rm -rf build/sw_tests
