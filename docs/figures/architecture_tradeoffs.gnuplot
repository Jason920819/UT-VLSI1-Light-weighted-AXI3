# Run from the repository root. Data comes from the archived comparison.json.
set terminal svg size 1050,720 font 'Arial,12' background rgb 'white'
set output 'docs/figures/architecture_tradeoffs.svg'
set multiplot layout 2,1 title 'Architecture comparison: equal constraints and fixed workloads'
set grid ytics
set style fill solid 0.85 border -1
set boxwidth 0.65
set xtics ('0 Ref' 0,'1 F' 1,'2 E' 2,'3 FE' 3,'4 S' 4,'5 FS' 5,'6 ES' 6,'7 FES' 7)
set yrange [0:20500]
set ylabel 'Routed cell area (um^2)'
set key off
plot 'docs/figures/architecture_tradeoffs.dat' using 1:2 with boxes lc rgb '#28768e', \
     '' using 1:($2+650):(sprintf('%.0f',$2)) with labels font ',11'
set ylabel 'Throughput relative to reference (%)'
set yrange [0:210]
set key top left
set boxwidth 0.28
set xlabel 'F: fast handoff   E: early release   S: split read/write admission'
plot 'docs/figures/architecture_tradeoffs.dat' using ($1-0.16):3 with boxes lc rgb '#28768e' title 'One master, overlapping read/write', \
     '' using ($1+0.16):4 with boxes lc rgb '#eaa34a' title 'Two masters, one slave, mixed'
unset multiplot
