export BLOOD_CC := $(CURDIR)/cc-blood
.PHONY: all check test smoke clean
all: rubrum
rubrum: $(filter-out %_tests.blood,$(wildcard *.blood)) native.c cc-blood Makefile
	blood build --release -o $@
check:
	blood check
	blood lint
test:
	blood test
smoke: rubrum
	./smoke.sh
clean:
	rm -f rubrum
