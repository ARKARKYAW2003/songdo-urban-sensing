function result = run_S5()
% RUN_S5  Team S5 - Waterfront hydrology & canal ecology (Aam Lake), scenarios S5-1 ... S5-5.
% Station STATION_WATERFRONT_CANAL (37.3980 N, 126.6210 E). Base MATLAB only (no toolboxes).
% Based on the team's S_5.m. Changes: (1) function + outputs/ folder instead of the current folder,
% (2) S5-4 time axis fixed (was 1/3600-s steps => ~1.5e9 samples), (3) hann()/square() replaced by
% base-MATLAB code, Hann coherent-gain correction added, (4) FIR primed to remove start-up dip,
% (5) multi-channel JSON + CSV export (4 channels x 30 minutes).
rng(42);
here = fileparts(mfilename('fullpath'));  outDir = fullfile(fileparts(here), 'outputs');
if ~exist(outDir, 'dir'), mkdir(outDir); end
fprintf('\n=== TEAM S5: Waterfront Hydrology (Aam Lake) ===\n');
result = struct('station_id', 'STATION_WATERFRONT_CANAL');

%% S5-1: hydrostatic water level + surface-wave rejection (causal FIR, N = 61, fc = 0.05 Hz)
Fs = 1;  t = (0:3599)';  rho = 1025;  g = 9.80665;
tide = 2.1 + 0.8*sin(2*pi*t/43200);
chop = 0.25*sin(2*pi*0.4*t) + 0.15*cos(2*pi*0.12*t);
p_hyd  = rho*g*tide/100;                                   % mbar (1 mbar = 100 Pa)
p_meas = p_hyd + rho*g*chop/100 + 0.05*randn(size(t));
N = 61;  M = (N-1)/2;  n = (0:N-1) - M;  wc = 2*pi*0.05/Fs;
h = (wc/pi)*sinc_(wc*n/pi);  w = 0.5 - 0.5*cos(2*pi*(0:N-1)/(N-1));
b = h.*w;  b = b/sum(b);                                   % DC gain = 1
[~, zi] = filter(b, 1, p_meas(1)*ones(N, 1));              % prime with steady state (no start-up dip)
p_filt = filter(b, 1, p_meas, zi);
lev_raw = p_meas*100/(rho*g);  lev_f = p_filt*100/(rho*g);
err_raw = mean(abs(lev_raw(121:end) - tide(121:end)));  err_f = mean(abs(lev_f(121:end) - tide(121:end)));
fprintf('S5-1  mean level error after 2 min: raw %.4f m -> filtered %.4f m | FIR delay %d samples = %d s\n', ...
        err_raw, err_f, M, M);
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S5-1 Water level wave rejection');
plot(t/60, lev_raw, 'Color', [.7 .7 .7]); hold on; plot(t/60, lev_f, 'b', 'LineWidth', 2); plot(t/60, tide, 'r--', 'LineWidth', 1.5);
grid on; xlabel('Time (minutes)'); ylabel('Water level (m)'); legend('Raw (wave chop)', 'Causal FIR low-pass', 'True tidal level', 'Location', 'northeast');
title('S5-1 Tidal hydrostatic level and surface-wave rejection'); set(f, 'Name', 'S5-1 Water Level'); saveas(f, fullfile(outDir, 'S5_1_water_level.png'));
result.S5_1 = struct('fir_taps', N, 'fc_Hz', 0.05, 'group_delay_s', M/Fs, 'err_raw_m', err_raw, 'err_filtered_m', err_f);

%% S5-2: turbidity pulse tracking (asymmetric peak-preserving causal filter)
ts = (0:1800)';
turb = 2.0 + 0.003*ts + 0.8*randn(size(ts));               % bio-film drift + noise
i1 = (600:650)';   turb(i1+1) = turb(i1+1) + 18*exp(-((i1-620).^2)/50);
i2 = (1200:1280)'; turb(i2+1) = turb(i2+1) + 35*exp(-((i2-1230).^2)/100);
aUp = 0.85;  aDn = 0.02;  tf = zeros(size(turb));  tf(1) = turb(1);
for k = 2:numel(turb)
    if turb(k) > tf(k-1), al = aUp; else, al = aDn; end
    tf(k) = al*turb(k) + (1-al)*tf(k-1);
end
fprintf('S5-2  runoff pulses: filtered peak %.1f NTU (t=%d s) and %.1f NTU (t=%d s); limit 15 NTU\n', ...
        max(tf(601:700)), find(tf(601:700) == max(tf(601:700)))+599, max(tf(1201:1300)), find(tf(1201:1300) == max(tf(1201:1300)))+1199);
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S5-2 Turbidity pulses');
plot(ts/60, turb, 'Color', [.85 .6 .3]); hold on; plot(ts/60, tf, 'k', 'LineWidth', 2); yline(15, 'r--', '15 NTU limit');
grid on; xlabel('Time (minutes)'); ylabel('Turbidity (NTU)'); legend('Raw nephelometer', 'Peak-preserving filter', 'Location', 'northeast');
title('S5-2 Stormwater runoff turbidity pulses'); set(f, 'Name', 'S5-2 Turbidity'); saveas(f, fullfile(outDir, 'S5_2_turbidity.png'));
result.S5_2 = struct('alpha_up', aUp, 'alpha_down', aDn, 'peak1_NTU', max(tf(601:700)), 'peak2_NTU', max(tf(1201:1300)));

%% S5-3: conductivity-temperature inversion (+2.1 %/degC)
th = linspace(0, 24, 1440)';
Tw = 15 + 4*sin(2*pi*th/24 - pi/2);
Str = 28 + 3*(th >= 10 & th <= 16);
sig = Str.*(1 + 0.021*(Tw-15)) + 0.2*randn(size(th));
Sest = sig./(1 + 0.021*(Tw-15));
fprintf('S5-3  salinity error: uncompensated %.3f PSU -> compensated %.3f PSU\n', mean(abs(sig-Str)), mean(abs(Sest-Str)));
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S5-3 Salinity inversion');
subplot(2,1,1); plot(th, sig, 'm'); grid on; ylabel('Conductivity-derived (raw)'); title('Measured conductivity \sigma(t)');
subplot(2,1,2); plot(th, Str, 'r--', 'LineWidth', 1.5); hold on; plot(th, Sest, 'b', 'LineWidth', 1.2); grid on;
xlabel('Time (hours)'); ylabel('Salinity (PSU)'); legend('True', 'Temperature-compensated', 'Location', 'northeast');
title('S5-3 Temperature-compensated salinity'); set(f, 'Name', 'S5-3 Salinity'); saveas(f, fullfile(outDir, 'S5_3_salinity.png'));
result.S5_3 = struct('tempco_per_degC', 0.021, 'err_uncompensated_PSU', mean(abs(sig-Str)), 'err_compensated_PSU', mean(abs(Sest-Str)));

%% S5-4: M2 tidal harmonic vs 24 h sluice-gate cycle (hourly samples, 5 days)
Nh = 120;  th4 = (0:Nh-1)';                                % hours
fM2 = 1/12.42;
x4 = 1.2*sin(2*pi*fM2*th4) + 0.8*(mod(th4, 24) < 2.4) + 0.1*randn(Nh, 1);   % 10 % duty sluice pulses
x4 = x4 - mean(x4);                                        % remove DC so the low-frequency bins are clean
wn = 0.5 - 0.5*cos(2*pi*(0:Nh-1)'/(Nh-1));                 % Hann
NF = 2^14;  X = fft(x4.*wn, NF);
P1 = abs(X(1:NF/2+1))/(Nh*mean(wn));  P1(2:end-1) = 2*P1(2:end-1);   % coherent-gain corrected amplitude
fq = (0:NF/2)'/NF;                                         % cycles per hour
band = fq > 0.06 & fq < 0.10;  [pk, ip] = max(P1.*band);   fpk = fq(ip);
fprintf('S5-4  M2 peak at %.4f cph -> period %.2f h (true 12.42 h), amplitude %.2f m (true 1.2 m)\n', fpk, 1/fpk, pk);
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S5-4 M2 tide and sluice');
plot(fq, P1, 'b', 'LineWidth', 1.6); grid on; hold on;
xline(fM2, 'r--', 'M_2 (12.42 h)'); xline(1/24, 'k--', 'Sluice cycle (24 h)'); xlim([0 0.2]);
xlabel('Frequency (cycles/hour)'); ylabel('Amplitude (m)'); title('S5-4 Tidal harmonic spectrum and sluice-gate transients');
set(f, 'Name', 'S5-4 Tidal Harmonics'); saveas(f, fullfile(outDir, 'S5_4_harmonic_spectrum.png'));
result.S5_4 = struct('M2_peak_cph', fpk, 'M2_period_h', 1/fpk, 'M2_amplitude_m', pk);

%% S5-5: telemetry export - 4 channels x 30 one-minute records, quality flags, JSON + CSV
nMin = 30;  t0 = datetime(2026,10,22,15,0,0, 'TimeZone', 'UTC');
fmt = 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z''';
rec = struct('timestamp', {}, 'channel', {}, 'raw_value', {}, 'filtered_value', {}, 'unit', {}, 'quality_flag', {});
k = 0;
for m = 1:nMin
    s = (60*(m-1)+1):(60*m);
    tm = t0 + minutes(m-1);  tm.Format = fmt;  stamp = char(tm);
    Twr = Tw(m) + 0.05*randn;  Twf = mean(Tw(max(1,m-4):m));
    qT = 'GOOD';  if mean(tf(s)) > 15, qT = 'OUT_OF_RANGE'; end
    qS = 'GOOD';  if Sest(m) < 26 || Sest(m) > 32, qS = 'OUT_OF_RANGE'; end
    row = {'WATER_LEVEL_M',  'm',    mean(lev_raw(s)), mean(lev_f(s)), 'GOOD';
           'WATER_TEMP_C',   'degC', Twr,              Twf,            'GOOD';
           'SALINITY_PSU',   'PSU',  sig(m),           Sest(m),        qS;
           'TURBIDITY_NTU',  'NTU',  mean(turb(s)),    mean(tf(s)),    qT};
    for c = 1:4
        k = k + 1;
        rec(k).timestamp = stamp;  rec(k).channel = row{c,1};
        rec(k).raw_value = round(row{c,3}*1000)/1000;  rec(k).filtered_value = round(row{c,4}*1000)/1000;
        rec(k).unit = row{c,2};  rec(k).quality_flag = row{c,5};
    end
end
gen = datetime('now', 'TimeZone', 'UTC');  gen.Format = 'yyyy-MM-dd''T''HH:mm:ss''Z''';
pkt = struct('schema_version', '1.0', 'generated_at', char(gen), 'station_id', 'STATION_WATERFRONT_CANAL', ...
             'latitude', 37.3980, 'longitude', 126.6210, 'records', rec, 'synthetic_data', true);
fid = fopen(fullfile(outDir, 'S5_telemetry.json'), 'w');  assert(fid >= 0, 'Cannot write S5_telemetry.json');
fprintf(fid, '%s', jsonencode(pkt, 'PrettyPrint', true));  fclose(fid);
writetable(struct2table(rec), fullfile(outDir, 'S5_telemetry.csv'));
nBad = sum(~strcmp({rec.quality_flag}, 'GOOD'));
fprintf('S5-5  %d records written (%d flagged OUT_OF_RANGE: turbidity > 15 NTU or salinity outside 26-32 PSU)\n', numel(rec), nBad);
f = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S5-5 Telemetry and MEIS');
cn = {'WATER_LEVEL_M', 'WATER_TEMP_C', 'SALINITY_PSU', 'TURBIDITY_NTU'};
for c = 1:4
    sel = strcmp({rec.channel}, cn{c});  rr = [rec(sel).raw_value];  ff = [rec(sel).filtered_value];  bad = ~strcmp({rec(sel).quality_flag}, 'GOOD');
    subplot(2,2,c); plot(1:nMin, rr, 'Color', [.7 .7 .7]); hold on; plot(1:nMin, ff, 'b', 'LineWidth', 1.3);
    plot(find(bad), rr(bad), 'rx', 'MarkerSize', 8); grid on; xlabel('Minute'); title(strrep(cn{c}, '_', '\_'));
end
set(f, 'Name', 'S5-5 Telemetry Export'); saveas(f, fullfile(outDir, 'S5_5_telemetry_export.png'));
result.S5_5 = struct('records', numel(rec), 'flagged', nBad, 'json', fullfile(outDir, 'S5_telemetry.json'));
save(fullfile(outDir, 'S5_results.mat'), 'result');
end

function y = sinc_(x)
% base-MATLAB normalised sinc (sinc() needs the Signal Processing Toolbox)
y = ones(size(x));  nz = x ~= 0;  y(nz) = sin(pi*x(nz))./(pi*x(nz));
end
