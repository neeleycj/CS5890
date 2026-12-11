LATEXMK ?= latexmk

.PHONY: all clean
all:
	$(LATEXMK) -pdf -interaction=nonstopmode -halt-on-error main-ccs.tex

clean:
	$(LATEXMK) -C main-ccs.tex
