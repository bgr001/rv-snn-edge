# Seed level power

The three-seed h96 reference arm uses dense h96, 2000 ms windows, pool 4, cap 7,
beta 7/8 and 20 epochs. Best validation is 0.8531, 0.8322 and 0.8252 for seeds
0, 1 and 2. Test accuracy on the full 264 recordings is 0.7311, 0.6894 and 0.7045.

| Quantity | Mean | Sample standard deviation | 95 percent confidence half width |
|---|---:|---:|---:|
| Best validation | 0.8368 | 0.0145 | 3.6 points |
| Test accuracy | 0.7083 | 0.0211 | 5.2 points |

The half widths use the t distribution with two degrees of freedom. They describe
the uncertainty of a three-seed mean, not the spread of individual runs.

With three seeds per arm the pre-committed band of about 4.5 validation points is
close to the resolution limit. It rejects a regression of six points, as the
RSNN and RSNN plus ALIF screens did, and it cannot resolve a gain of two points.
Equal sized independent arms need about nine seeds to detect a two point
validation gain with 80 percent power at the 5 percent level, and about thirty
four seeds to detect a one point gain.

Screens with three seeds remain useful for detecting large regressions. They do
not support promotion claims about gains smaller than about four points. The
mechanism-enabling arm therefore uses nine seeds per arm and a same-batch
reference. Its decision rule is set from this power calculation rather than from
the three-seed band.
