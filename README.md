# Songdo Urban Sensing

A MATLAB signal-processing project that turns five noisy sensor streams from Songdo (Incheon, South Korea) into clean, quality-flagged telemetry. It covers pedestrian flow, street noise, micro-weather, air quality and canal water. Everything is classical signal processing (no machine learning), runs in base MATLAB with no toolboxes, and ends in one validated JSON/CSV packet format.

Built as a team project (5 students, one station each) for *Signal and System Design* at Inha University. See [My part](#my-part) for what I did.

## Demo

| | |
|---|---|
| Engineering instrument (live scope + spectrum + telemetry) | [`demo_videos/SongdoApp_demo_captioned.mp4`](demo_videos/SongdoApp_demo_captioned.mp4) |
| Task launcher (pick a station and scenario, run, test, merge, post) | [`demo_videos/SongdoLauncher_demo_captioned.mp4`](demo_videos/SongdoLauncher_demo_captioned.mp4) |
| One recording per station | [`S1`](demo_videos/S1_demo_captioned.mp4) · [`S2`](demo_videos/S2_demo_captioned.mp4) · [`S3`](demo_videos/S3_demo_captioned.mp4) · [`S4`](demo_videos/S4_demo_captioned.mp4) · [`S5`](demo_videos/S5_demo_captioned.mp4) |

![S3 results](docs/figures/S3_results.png)
*S3 Central Park weather: filtered temperature, humidity, wind speed and wind direction from real KMA data.*

![S3 vs KMA](docs/figures/S3_vs_KMA.png)
*Our filtered output compared with the KMA reference.*

## Documents

- [`docs/Songdo_Urban_Sensing_Final_Report.pdf`](docs/Songdo_Urban_Sensing_Final_Report.pdf): the full 22-page report (design, equations, results).
- [`docs/Songdo_Urban_Sensing_Demo.pptx`](docs/Songdo_Urban_Sensing_Demo.pptx): the 13-slide demo deck with the videos.
- [`docs/evidence_matlab_figures/`](docs/evidence_matlab_figures): screenshots of the real MATLAB runs for every scenario.

## The signal chain

Every station uses the same seven stages:

`physical signal → sensor model (ZOH discretisation) → anti-alias FIR → ADC (quantisation) → causal FIR / filters → features and events → Sensor Grid JSON`

| Station | Location | Scenarios | Main techniques |
|---|---|---|---|
| S1 | Convensia, pedestrian flow | PIR step response, anti-aliasing + 12-bit ADC, entry/exit counting, crowd density | exact ZOH `a = exp(-Ts/tau)`, windowed-sinc FIR, Schmitt trigger with lockout, SQNR = 6.02B + 1.76 dB |
| S2 | Technopark, traffic acoustics | aliasing demo, A-weighting, STFT, siren detection, Leq | notch + FIR, A-weighting, STFT, hysteresis on 650/950 Hz siren |
| S3 | Central Park, micro-weather (real KMA ASOS data) | thermal lag compensation, gust detection, humidity, pressure, wind | step-response compensator (12 s lag to about 2.4 s), vector-averaged wind, sea-level pressure |
| S4 | Techno-Park, air quality | PM2.5, NDIR CO2, VOC, CAI grade | 45-tap FIR, 24 h baseline auto-zero, Kalman smoothing, Korean CAI grading |
| S5 | Waterfront canal | water level, turbidity, salinity, tide | FIR to keep tide and drop waves, temperature-compensated conductivity, M2 tide at 12.42 h |

Two design rules I cared about: filters are **causal with carried state** (no `filtfilt`), so the same code could run on a live stream, and every record gets a **quality flag** (`GOOD`, `DROPOUT`, `OUT_OF_RANGE`, `SUSPECT_JUMP`).

## Quick start

Needs MATLAB R2023b or newer (base MATLAB only).

```matlab
cd matlab
SongdoLauncher            % two dropdowns (task, subtask) + RUN SELECTED TASK
```

| Command (in `matlab/`) | What it does |
|---|---|
| `SongdoLauncher` | integrated UI for all 25 scenarios, instrument, tests, merge and post |
| `run_all_scenarios` | S1 to S5 in order, then merge telemetry |
| `run_S1_complete`, `run_S2`, `S3/S3`, `run_S4`, `run_S5` | one station |
| `app = SongdoSensorApp;` | live oscilloscope, spectrum and telemetry console |
| `cd tests; run_all_tests` | 10 automatic checks |
| `merge_sensor_grid` | validate the five packets and write `SensorGrid_ALL.json/csv` |

Mock downstream receiver (Python 3, standard library only):

```bash
python integration/mock_receiver.py       # http://localhost:8080/api/v1/telemetry
python integration/post_telemetry.py      # posts S1..S5, prints HTTP status
python tools/merge_and_validate.py        # independent schema check
```

A valid packet returns HTTP 200, a broken one returns 400 with the list of errors.

## Results

- **10 / 10 automatic checks pass** (`matlab/tests/run_all_tests.m`, last console output in `matlab/tests/last_run_octave.txt`): registry, haversine distance, quality flags, SQNR, FIR linear phase, streaming equals batch, ZOH stability, Hann-window FFT amplitude, hysteresis, schema.
- **6,780 telemetry records** across 5 stations and 20 channels, schema 1.0 (`telemetry/`).
- **Receiver check:** 5 valid packets accepted (200), 1 deliberately broken packet rejected (400).

## Repository layout

```
matlab/        station runners, launcher, instrument app, merge, tests
  apps/        SongdoSensorApp.m
  S3/          S3.m + real KMA ASOS observations (public data, Korea Meteorological Administration)
  tests/       run_all_tests.m
integration/   mock_receiver.py, post_telemetry.py
tools/         Python helpers (telemetry generation, merge and validation)
telemetry/     reference run: S1..S5 JSON/CSV and SensorGrid_ALL
demo_videos/   captioned screen recordings
docs/          final report, demo deck, result figures, MATLAB run screenshots
```

## Honest limits

- S1, S2, S4 and S5 inputs are **synthetic** (fixed seed `rng(42)`), not live sensors. S3 uses real KMA data.
- The checks ran in MATLAB for the recordings and in GNU Octave 8.4 for `run_all_tests`. The launcher window (uifigure callbacks) needs a real MATLAB session.

## My part

I was on the five-person team, built the **S1 pedestrian-flow station** (PIR model, anti-alias FIR, ADC, Schmitt-trigger counting, crowd-surge alarm), the **integration** (launcher, merge, receiver check, tests) and wrote the **report**. S2 to S5 were built by my teammates, who each owned one station.

## Credits

Course: Signal and System Design, Inha University, taught by Prof. Mehdi Pirahandeh. S3 uses open observations from the Korea Meteorological Administration (KMA ASOS).
