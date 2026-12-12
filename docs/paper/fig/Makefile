
pdf: crossbar_standalone.pdf linkedfifo1_standalone.pdf linkedfifo2_standalone.pdf linkedfifo3_standalone.pdf linkedfifo4_standalone.pdf omega_standalone.pdf omegamemory_standalone.pdf portresources_standalone.pdf portthroughput_standalone.pdf reordermemory_standalone.pdf reorderthroughput_standalone.pdf standard_standalone.pdf width_standalone.pdf compare_area_standalone.pdf compare_frequencies_standalone.pdf dual_port_ram_banking_standalone.pdf interleaving_addressing_standalone.pdf reorder_example1_standalone.pdf reorder_example2_standalone.pdf reorder_example3_standalone.pdf reorder_example4_standalone.pdf reorder_example5_standalone.pdf reorder_example6_standalone.pdf sequencial_addressing_standalone.pdf xor_memory_standalone.pdf xor_memory_example_standalone.pdf

eps: crossbar_standalone.eps linkedfifo1_standalone.eps linkedfifo2_standalone.eps linkedfifo3_standalone.eps linkedfifo4_standalone.eps omega_standalone.eps omegamemory_standalone.eps portresources_standalone.eps portthroughput_standalone.eps reordermemory_standalone.eps reorderthroughput_standalone.eps standard_standalone.eps width_standalone.eps compare_area_standalone.eps compare_frequencies_standalone.eps dual_port_ram_banking_standalone.eps interleaving_addressing_standalone.eps reorder_example1_standalone.eps reorder_example2_standalone.eps reorder_example3_standalone.eps reorder_example4_standalone.eps reorder_example5_standalone.eps reorder_example6_standalone.eps sequencial_addressing_standalone.eps xor_memory_standalone.eps xor_memory_example_standalone.eps

%.pdf : %.tex
	pdflatex $<

%.eps : %.pdf
	convert $< $@

clean:
	rm -f *.aux *.bbl *.dvi *.blg *.ps *.out *log *~
