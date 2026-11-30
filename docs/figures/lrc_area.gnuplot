# Run from repository root: gnuplot docs/figures/lrc_area.gnuplot
set terminal svg size 1050,480 font 'Arial,14' background rgb 'white'
set output 'docs/figures/lrc_area.svg'
set title 'Independent experiments: routed standard-cell area'
set ylabel 'Cell area (um^2)'
set yrange [0:30000]
set style fill solid 0.85 border -1
set boxwidth 0.65
set grid ytics
set key off
set label 'Same 6 ns constraint; typical educational FreePDK45 flow' at screen 0.5,0.025 center font ',11'
plot 'docs/figures/lrc_area.dat' using 0:2:xtic(1) with boxes lc rgb '#28768e', \
     '' using 0:($2+700):(sprintf('%.0f',$2)) with labels font ',12'
