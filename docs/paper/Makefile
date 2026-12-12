NAME = A_Scalable_Unsegmented_Multi-port_Memory_for_FPGA-based_Systems

.PHONY: all figures clean distclean

all: $(NAME).pdf

$(NAME).pdf: $(wildcard *.tex) $(wildcard *.bib) $(wildcard fig/*.tex)
	pdflatex -interaction=nonstopmode -halt-on-error $(NAME)
	bibtex $(NAME)
	pdflatex -interaction=nonstopmode -halt-on-error $(NAME)
	pdflatex -interaction=nonstopmode -halt-on-error $(NAME)

figures:
	$(MAKE) -C fig pdf

clean:
	rm -f $(NAME).aux $(NAME).bbl $(NAME).dvi $(NAME).blg $(NAME).ps $(NAME).out *.log *.fls *.fdb_latexmk *.synctex.gz *~
	$(MAKE) -C fig clean

distclean: clean
	rm -f $(NAME).pdf
	rm -f fig/*_standalone.pdf fig/*_standalone.eps
