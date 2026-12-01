# Benchmark summary

Speedup = T(1 worker) / T(n). Efficiency = speedup / n. vs baseline = T(baseline) / T(n), above 1 means Hadoop was faster than the script.

## 1g

| Job | Setup | Runs | Mean time (s) | Std dev (s) | Speedup | Efficiency | vs baseline |
|---|---|---|---|---|---|---|---|
| urls | Python baseline | 3 | 52.5 | 1.7 | - | - | - |
| urls | Hadoop, 1 worker | 3 | 135.2 | 7.6 | 1.00 | 1.00 | 0.39 |
| urls | Hadoop, 2 workers | 3 | 79.1 | 1.6 | 1.71 | 0.85 | 0.66 |
| urls | Hadoop, 3 workers | 3 | 67.6 | 9.2 | 2.00 | 0.67 | 0.78 |
| hosts | Python baseline | 3 | 52.4 | 1.9 | - | - | - |
| hosts | Hadoop, 1 worker | 3 | 136.1 | 5.7 | 1.00 | 1.00 | 0.38 |
| hosts | Hadoop, 2 workers | 3 | 70.3 | 7.0 | 1.94 | 0.97 | 0.75 |
| hosts | Hadoop, 3 workers | 3 | 90.7 | 25.3 | 1.50 | 0.50 | 0.58 |
| errors | Python baseline | 3 | 53.2 | 0.9 | - | - | - |
| errors | Hadoop, 1 worker | 3 | 114.8 | 3.2 | 1.00 | 1.00 | 0.46 |
| errors | Hadoop, 2 workers | 3 | 63.4 | 6.8 | 1.81 | 0.90 | 0.84 |
| errors | Hadoop, 3 workers | 3 | 75.8 | 13.5 | 1.51 | 0.50 | 0.70 |

## 5g

| Job | Setup | Runs | Mean time (s) | Std dev (s) | Speedup | Efficiency | vs baseline |
|---|---|---|---|---|---|---|---|
| urls | Python baseline | 3 | 267.5 | 6.9 | - | - | - |
| urls | Hadoop, 1 worker | 3 | 519.8 | 12.5 | 1.00 | 1.00 | 0.51 |
| urls | Hadoop, 2 workers | 3 | 379.0 | 30.9 | 1.37 | 0.69 | 0.71 |
| urls | Hadoop, 3 workers | 3 | 224.7 | 50.0 | 2.31 | 0.77 | 1.19 |
| hosts | Python baseline | 3 | 262.1 | 4.8 | - | - | - |
| hosts | Hadoop, 1 worker | 3 | 542.9 | 11.5 | 1.00 | 1.00 | 0.48 |
| hosts | Hadoop, 2 workers | 3 | 340.6 | 100.5 | 1.59 | 0.80 | 0.77 |
| hosts | Hadoop, 3 workers | 3 | 261.4 | 7.9 | 2.08 | 0.69 | 1.00 |
| errors | Python baseline | 3 | 249.7 | 5.6 | - | - | - |
| errors | Hadoop, 1 worker | 3 | 473.0 | 19.8 | 1.00 | 1.00 | 0.53 |
| errors | Hadoop, 2 workers | 3 | 325.8 | 37.5 | 1.45 | 0.73 | 0.77 |
| errors | Hadoop, 3 workers | 3 | 229.8 | 14.4 | 2.06 | 0.69 | 1.09 |
