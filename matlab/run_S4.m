function result = run_S4()
% RUN_S4  Team S4 - Air quality & canyon dispersion (Techno-Park R&D strip), scenarios S4-1 ... S4-5.
% Station STATION_TECHNOPARK_AIRQUALITY (37.3812 N, 126.6620 E). Base MATLAB only (no toolboxes).
% All inputs are deterministic synthetic signals (rng(42)); the AirKorea comparison in S4-5 uses a
% SIMULATED hourly reference - replace it with the official station 131233 download for real use.
rng(42);
here = fileparts(mfilename('fullpath'));  outDir = fullfile(fileparts(here), 'outputs');
if ~exist(outDir, 'dir'), mkdir(outDir); end
fprintf('\n=== TEAM S4: Air Quality (Techno-Park R&D strip) ===\n');
result = struct('station_id', 'STATION_TECHNOPARK_AIRQUALITY', 'synthetic_data', true);

%% S4-1: laser particle counter - 25 Hz analog anti-alias, 16-bit ADC (5 V), 45-tap FIR (5 Hz) at 100 Hz
FsHi = 1000;  Fs = 100;  Vfs = 5;  bits = 16;  q = Vfs/2^bits;
tHi = (0:1/FsHi:30-1/FsHi)';
plume  = 2.5 + 0.8*sin(2*pi*0.1*tHi);                      % slow PM2.5 plume (V)
flick  = 0.25*sin(2*pi*15*tHi);                            % diesel-soot flicker (15 Hz)
hum    = 0.30*sin(2*pi*120*tHi);                           % 120 Hz rectified-mains pickup
xHi    = plume + flick + hum + 0.01*randn(size(tHi));
xAA    = biquad_lp(xHi, 25, FsHi);                         % analog AA model: 2nd-order Butterworth, 25 Hz
idx    = 1:FsHi/Fs:numel(tHi);   t1 = tHi(idx);  xS = xAA(idx);
xQ     = min(max(q*round(xS/q), 0), Vfs - q);              % 16-bit mid-tread ADC
bF     = winsinc(45, 5, Fs);                               % windowed-sinc FIR, Hann, DC gain 1
yF     = filter(bF, 1, xQ);
tone   = 2.5 + 2.45*sin(2*pi*997*(0:19999)'/20000);        % near-full-scale tone for the SQNR check
eq     = q*round(tone/q) - tone;
sqnr_m = 10*log10(var(tone,1)/var(eq,1));                  % measured
sqnr_t = 6.02*bits + 1.76;                                 % theoretical
sym    = max(abs(bF - fliplr(bF)));                        % linear-phase symmetry error
H = @(f) abs(sum(bF.*exp(-1j*2*pi*f/Fs*(0:numel(bF)-1))));
fprintf('S4-1  q = %.2f uV | var(e) = %.3e vs q^2/12 = %.3e | SQNR %.1f dB (theory %.1f)\n', q*1e6, var(eq,1), q^2/12, sqnr_m, sqnr_t);
fprintf('      FIR: symmetry error %.1e, group delay %d samples = %.2f s, gain at 15 Hz = %.1f dB\n', sym, (numel(bF)-1)/2, (numel(bF)-1)/2/Fs, 20*log10(H(15)));
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S4-1 Laser particle counter');
subplot(2,1,1); plot(tHi(1:3000), xHi(1:3000), 'Color', [.7 .7 .7]); hold on; plot(tHi(1:3000), xAA(1:3000), 'b');
grid on; xlim([0 3]); xlabel('Time (s)'); ylabel('V'); legend('Photodiode + flicker + 120 Hz', 'After 25 Hz analog AA'); title('S4-1 Analog front end (1 kHz model)');
subplot(2,1,2); plot(t1, xQ, 'Color', [.7 .7 .7]); hold on; plot(t1, yF, 'r', 'LineWidth', 1.4); plot(t1, plume(idx), 'k--');
grid on; xlim([0 30]); xlabel('Time (s)'); ylabel('V'); legend('16-bit samples @100 Hz', 'FIR 5 Hz (causal)', 'True plume'); title('S4-1 Digital FIR removes soot flicker');
set(f, 'Name', 'S4-1 Particle Counter'); saveas(f, fullfile(outDir, 'S4_1_particle_counter.png'));
result.S4_1 = struct('q_V', q, 'var_e', var(eq,1), 'var_e_theory', q^2/12, 'SQNR_meas_dB', sqnr_m, 'SQNR_theory_dB', sqnr_t, ...
                     'fir_symmetry_error', sym, 'group_delay_s', (numel(bF)-1)/2/Fs, 'gain_15Hz_dB', 20*log10(H(15)));

%% S4-2: NDIR CO2 (tau = 30 s, Ts = 1 s) + 24 h Automatic Baseline Calibration
Ts = 1;  tau = 30;  a = exp(-Ts/tau);  bb = 1 - a;
stp = filter([0 bb], [1 -a], [400*ones(100,1); 1000*ones(400,1)], 400);   % 400 -> 1000 ppm step
tr  = find(stp >= 400+0.9*600, 1) - find(stp >= 400+0.1*600, 1);
fprintf('S4-2  a = %.5f, b = %.5f | 10-90%% rise %d s (theory %.1f s)\n', a, bb, tr, tau*log(9));
nS = 72*3600;  ts = (0:nS-1)';                              % 72 h at 1 Hz
co2T = 400 + 150*(0.5 - 0.5*cos(2*pi*ts/86400)).^2;        % true ambient, night floor 400 ppm
yS   = filter([0 bb], [1 -a], co2T, 400);            % chamber diffusion (ZOH)
yD   = yS + 0.5*ts/3600 + 1.0*randn(nS, 1);                % + thermopile drift 0.5 ppm/h + noise
mn   = min(reshape(yD, 60, []), [], 1)';                   % per-minute minimum
base = movmin(mn, [1439 0]);                               % causal 24 h running minimum
corr = yD - repelem(base, 60) + 400;                       % ABC: force the 24 h floor back to 400 ppm
L24  = nS-86400+1:nS;
eRaw = mean(abs(yD(L24) - yS(L24)));  eABC = mean(abs(corr(L24) - yS(L24)));
fprintf('      last 24 h mean error: drifted %.1f ppm -> ABC corrected %.1f ppm\n', eRaw, eABC);
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S4-2 NDIR CO2 baseline');
subplot(2,1,1); plot((0:499)', stp, 'b', 'LineWidth', 1.4); hold on; yline(400+0.9*600, '--'); yline(400+0.1*600, '--');
grid on; xlabel('Time (s)'); ylabel('ppm'); title('S4-2 NDIR step response (ZOH, tau = 30 s)');
subplot(2,1,2); plot(ts(1:60:end)/3600, yD(1:60:end), 'Color', [.8 .5 .3]); hold on; plot(ts(1:60:end)/3600, corr(1:60:end), 'b'); plot(ts(1:60:end)/3600, yS(1:60:end), 'k--');
grid on; xlabel('Time (h)'); ylabel('ppm'); legend('Drifting sensor', 'ABC corrected', 'Drift-free sensor', 'Location', 'northwest'); title('S4-2 Automatic baseline calibration (24 h)');
set(f, 'Name', 'S4-2 NDIR CO2 and ABC'); saveas(f, fullfile(outDir, 'S4_2_ndir_co2_abc.png'));
result.S4_2 = struct('a', a, 'b', bb, 'rise_time_s', tr, 'rise_theory_s', tau*log(9), 'err_drift_ppm', eRaw, 'err_abc_ppm', eABC);

%% S4-3: PID VOC - 60 Hz notch (r = 0.96) + steady-state Kalman filter
Fv = 1000;  tv = (0:1/Fv:20-1/Fv)';
voc = 100 + 150*(tv >= 10);                                % true VOC step 100 -> 250 ppb
zv  = voc + 30*sin(2*pi*60*tv) + 20*randn(size(tv));       % 60 Hz pickup + shot noise
w0 = 2*pi*60/Fv;  r = 0.96;
bn = [1 -2*cos(w0) 1];  an = [1 -2*r*cos(w0) r^2];
bn = bn*sum(an)/sum(bn);                                   % unity gain at DC
zn = filter(bn, an, zv);
Q = 0.2;  R = 20^2;  Pp = (Q + sqrt(Q^2 + 4*Q*R))/2;  Kg = Pp/(Pp + R);   % steady-state gain
xh = zeros(size(zn));  xh(1) = zn(1);
for k = 2:numel(zn), xh(k) = xh(k-1) + Kg*(zn(k) - xh(k-1)); end
amp = @(x, i) 2*abs(mean(x(i).*exp(-1j*2*pi*60*tv(i))));   % 60 Hz amplitude
i0 = find(tv >= 2 & tv < 8);
fprintf('S4-3  60 Hz amplitude %.1f -> %.2f ppb | noise std %.1f -> %.2f ppb | Kalman gain %.4f\n', ...
        amp(zv,i0), amp(zn,i0), std(zv(i0)-voc(i0)), std(xh(i0)-voc(i0)), Kg);
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S4-3 VOC notch and Kalman');
plot(tv, zv, 'Color', [.8 .8 .8]); hold on; plot(tv, zn, 'Color', [.5 .7 1]); plot(tv, xh, 'r', 'LineWidth', 1.5); plot(tv, voc, 'k--');
grid on; xlabel('Time (s)'); ylabel('VOC (ppb)'); legend('Raw PID', 'After 60 Hz notch', 'Kalman', 'True'); title('S4-3 Notch + steady-state Kalman smoothing');
set(f, 'Name', 'S4-3 VOC Notch and Kalman'); saveas(f, fullfile(outDir, 'S4_3_voc_kalman.png'));
result.S4_3 = struct('notch_r', r, 'kalman_gain', Kg, 'hum60_before', amp(zv,i0), 'hum60_after', amp(zn,i0), ...
                     'noise_before', std(zv(i0)-voc(i0)), 'noise_after', std(xh(i0)-voc(i0)));

%% S4-4: Korean CAI categories for PM2.5
test = [5 15 16 35 36 75 76 120];
[sc, lv] = cai_pm25(test);
grades = {'Good', 'Moderate', 'Unhealthy', 'Very Unhealthy'};
assert(isequal(lv, [1 1 2 2 3 3 4 4]), 'PM2.5 boundary categories are wrong');
fprintf('S4-4  PM2.5 -> CAI score / grade:\n');
for k = 1:numel(test), fprintf('      %5.0f ug/m3 -> %5.1f  %s\n', test(k), sc(k), grades{lv(k)}); end
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S4-4 CAI categories');
subplot(2,1,1); plot(test, sc, 'bo-', 'LineWidth', 1.3); grid on; xlabel('PM2.5 (ug/m^3)'); ylabel('CAI score'); title('S4-4 PM2.5 to CAI score (piecewise linear)');
subplot(2,1,2); stairs(test, lv, 'r', 'LineWidth', 1.3); grid on; ylim([0.5 4.5]); yticks(1:4); yticklabels({'Good','Moderate','Unhealthy','Very Unhealthy'}); xlabel('PM2.5 (ug/m^3)'); title('CAI grade at the boundary test values');
set(f, 'Name', 'S4-4 CAI Categories'); saveas(f, fullfile(outDir, 'S4_4_cai_categories.png'));
result.S4_4 = struct('pm25', test, 'cai_score', sc, 'level', lv);

%% S4-5: telemetry - 180 one-minute records x 4 channels, quality flags, JSON + CSV, hourly benchmark
nMin = 180;  m = (0:nMin-1)';
pmT   = 14 + 30*exp(-((m-70)/18).^2);                      % canyon rush-hour plume
pm25r = pmT + 1.2*randn(nMin,1);  pm25r(46) = pm25r(46) + 60;   % one injected spike -> SUSPECT_JUMP
pm10r = 1.7*pmT + 4 + 2*randn(nMin,1);
aM = exp(-60/tau);  co2T = 420 + 90*exp(-((m-75)/20).^2);
co2s = filter([0 1-aM], [1 -aM], co2T, 420);  co2r = co2s + randn(nMin,1);
cm = @(x) movmean(x, [4 0]);                               % causal 5-minute mean
pm25f = cm(pm25r);  pm10f = cm(pm10r);  co2f = cm(co2r);
[cs, cl] = cai_pm25(pm25f);
t0 = datetime(2026,10,22,15,0,0, 'TimeZone', 'UTC');  fmt = 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z''';
rec = struct('timestamp', {}, 'channel', {}, 'raw_value', {}, 'filtered_value', {}, 'unit', {}, 'quality_flag', {});
k = 0;
for i = 1:nMin
    tm = t0 + minutes(i-1);  tm.Format = fmt;  stamp = char(tm);
    row = {'PM25_UG_M3',    'ug/m3', pm25r(i), pm25f(i), qflag(pm25r, i, 0, 1000, 0.25);
           'PM10_UG_M3',    'ug/m3', pm10r(i), pm10f(i), qflag(pm10r, i, 0, 1500, 0.50);
           'CO2_NDIR_PPM',  'ppm',   co2r(i),  co2f(i),  qflag(co2r,  i, 300, 5000, 5.0);
           'AQI_CAI_LEVEL', 'index', cs(i),    cl(i),    'GOOD'};
    for c = 1:4
        k = k + 1;
        rec(k).timestamp = stamp;  rec(k).channel = row{c,1};
        rec(k).raw_value = round(row{c,3}*1000)/1000;  rec(k).filtered_value = round(row{c,4}*1000)/1000;
        rec(k).unit = row{c,2};  rec(k).quality_flag = row{c,5};
    end
end
gen = datetime('now', 'TimeZone', 'UTC');  gen.Format = 'yyyy-MM-dd''T''HH:mm:ss''Z''';
pkt = struct('schema_version', '1.0', 'generated_at', char(gen), 'station_id', 'STATION_TECHNOPARK_AIRQUALITY', ...
             'latitude', 37.3812, 'longitude', 126.6620, 'records', rec, 'synthetic_data', true);
fid = fopen(fullfile(outDir, 'S4_telemetry.json'), 'w');  assert(fid >= 0, 'Cannot write S4_telemetry.json');
fprintf(fid, '%s', jsonencode(pkt, 'PrettyPrint', true));  fclose(fid);
writetable(struct2table(rec), fullfile(outDir, 'S4_telemetry.csv'));
flags = {rec.quality_flag};
fprintf('S4-5  %d records written | SUSPECT_JUMP: %d | OUT_OF_RANGE: %d | DROPOUT: %d\n', numel(rec), ...
        sum(strcmp(flags,'SUSPECT_JUMP')), sum(strcmp(flags,'OUT_OF_RANGE')), sum(strcmp(flags,'DROPOUT')));
ref = [mean(pmT(1:60)) mean(pmT(61:120)) mean(pmT(121:180))] + 1.5;     % SIMULATED AirKorea hourly PM2.5
our = [mean(pm25f(1:60)) mean(pm25f(61:120)) mean(pm25f(121:180))];
fprintf('      hourly PM2.5 vs SIMULATED AirKorea 131233 reference: mean abs diff %.2f ug/m3\n', mean(abs(our - ref)));
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S4-5 Telemetry and AirKorea');
subplot(2,1,1); plot(m, pm25r, 'Color', [.75 .75 .75]); hold on; plot(m, pm25f, 'b', 'LineWidth', 1.4);
yline(15, 'g--'); yline(35, 'y--'); yline(75, 'r--'); grid on; xlabel('Minute'); ylabel('PM2.5 (ug/m^3)'); legend('Raw', 'Filtered', 'Location', 'northeast'); title('S4-5 PM2.5 and CAI grade limits');
subplot(2,1,2); stairs(m, cl); grid on; xlabel('Minute'); ylabel('CAI level (1-4)'); ylim([0.5 4.5]); title('S4-4/S4-5 CAI grade');
set(f, 'Name', 'S4-5 Telemetry Export'); saveas(f, fullfile(outDir, 'S4_5_telemetry_overview.png'));
result.S4_5 = struct('records', numel(rec), 'hourly_pm25_ours', our, 'hourly_pm25_ref_simulated', ref, 'json', fullfile(outDir, 'S4_telemetry.json'));
save(fullfile(outDir, 'S4_results.mat'), 'result');
end

% ---------------------------------------------------------------------------
function y = biquad_lp(x, fc, Fs)
% 2nd-order Butterworth low-pass (RBJ biquad, Q = 1/sqrt(2)) used as the analog anti-alias model
w0 = 2*pi*fc/Fs;  al = sin(w0)/(2/sqrt(2));  c = cos(w0);
b = [(1-c)/2, 1-c, (1-c)/2];  a = [1+al, -2*c, 1-al];
y = filter(b/a(1), a/a(1), x);
end

function b = winsinc(N, fc, Fs)
% causal windowed-sinc low-pass, Hann window, DC gain 1, symmetric (linear phase)
M = (N-1)/2;  n = (0:N-1) - M;  wc = 2*pi*fc/Fs;
x = wc*n/pi;  s = ones(size(x));  nz = x ~= 0;  s(nz) = sin(pi*x(nz))./(pi*x(nz));
b = (wc/pi)*s .* (0.5 - 0.5*cos(2*pi*(0:N-1)/(N-1)));
b = b/sum(b);
end

function [score, lvl] = cai_pm25(c)
% Korean CAI for PM2.5: Good 0-15, Moderate 16-35, Unhealthy 36-75, Very Unhealthy >75 (ug/m3)
lvl = 1 + (c > 15) + (c > 35) + (c > 75);
cLo = [0 16 36 76];  cHi = [15 35 75 500];  iLo = [0 51 101 251];  iHi = [50 100 250 500];
score = iLo(lvl) + (c - cLo(lvl)).*(iHi(lvl) - iLo(lvl))./(cHi(lvl) - cLo(lvl));
score = min(max(score, iLo(lvl)), iHi(lvl));
end

function q = qflag(x, i, xmin, xmax, dmax)
% Handbook eq. (15): DROPOUT / OUT_OF_RANGE / SUSPECT_JUMP (rate in units per second, 1-min samples) / GOOD
if isnan(x(i)), q = 'DROPOUT';
elseif x(i) < xmin || x(i) > xmax, q = 'OUT_OF_RANGE';
elseif i > 1 && abs(x(i) - x(i-1))/60 > dmax, q = 'SUSPECT_JUMP';
else, q = 'GOOD';
end
end
