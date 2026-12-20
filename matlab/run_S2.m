function run_S2()
% RUN_S2  Traffic acoustics (Technopark / Convensia Blvd) - scenarios S2-1 ... S2-5.
% Standalone: base MATLAB only (helper functions are at the bottom of this file).
    rng(42);
    fprintf('\n=== TEAM S2: Traffic Acoustic Fleet (Technopark) ===\n');
    s2_1();  s2_2();  s2_3();  s2_4();  s2_5();
end

% ---------------------------------------------------------------------------
function s2_1()
% S2-1  Remove 60 Hz hum, then 48 kHz -> 8 kHz decimation with an anti-alias FIR.
    fprintf('\nS2-1  60 Hz notch + anti-alias FIR + decimation (48 kHz -> 8 kHz)\n');
    Fs = 48000;  M = 6;  t = (0:2*Fs-1)'/Fs;
    wanted = 0.30*sin(2*pi*500*t) + 0.20*sin(2*pi*1500*t);
    x = wanted + 0.30*sin(2*pi*60*t) + 0.25*sin(2*pi*18000*t);   % hum + 18 kHz inverter noise
    [bn, an] = nt_notch(60, Fs, 1 - pi*(60/30)/Fs);       % Q = 30 -> bandwidth 2 Hz
    xn = filter(bn, an, x);
    h  = nt_fir(101, 3600, Fs);                    % N=101, fc=3.6 kHz
    xf = filter(h, 1, xn);
    y_good = xf(1:M:end);                                         % WITH anti-alias filter
    y_bad  = xn(1:M:end);                                         % decimate WITHOUT it
    last = numel(y_good) - 8000 + 1;                              % analyse the last 1 s
    [f, Pg] = nt_spectrum(y_good(last:end), 8000);
    [~, Pb] = nt_spectrum(y_bad(last:end), 8000);
    [~, P0] = nt_spectrum(x(end-Fs+1:end), Fs);
    [~, i2k] = min(abs(f - 2000));        % 18 kHz folds to |18000 - 2*8000| = 2000 Hz
    [~, i60] = min(abs(f - 60));
    [f0, ~] = nt_spectrum(x(end-Fs+1:end), Fs);
    [~, i60o] = min(abs(f0 - 60));
    chk('Without the FIR, 18 kHz folds to a 2 kHz ghost', Pb(i2k) > 0.2, sprintf('ghost = %.3f', Pb(i2k)));
    chk('With the FIR the 2 kHz ghost is gone (< 0.01)', Pg(i2k) < 0.01, sprintf('ghost = %.5f', Pg(i2k)));
    chk('60 Hz hum reduced by > 30 dB', 20*log10(Pg(i60)/P0(i60o)) < -30, ...
        sprintf('%.1f dB', 20*log10(Pg(i60)/P0(i60o))));
    [~, i500] = min(abs(f - 500));
    chk('Wanted 500 Hz tone preserved (0.30 +/- 5%)', abs(Pg(i500) - 0.30) < 0.015, sprintf('%.3f', Pg(i500)));
    fig = nt_newfig();
    plot(f, Pb, 'r'); hold on; plot(f, Pg, 'b', 'LineWidth', 1.4); grid on;
    xlabel('Frequency (Hz)'); ylabel('Amplitude'); legend('Decimate without filter', 'With 101-tap FIR');
    title('S2-1  8 kHz spectrum: the 18 kHz noise would fold to 2 kHz');
    nt_saveplot(fig, 'S2_1_decimation');
end

% ---------------------------------------------------------------------------
function s2_2()
% S2-2  A-weighting filter (what the human ear "hears") at Fs = 8 kHz.
    fprintf('\nS2-2  IEC 61672 A-weighting filter\n');
    Fs = 8000;  sos = nt_aweight(Fs);
    g = @(f) 20*log10(abs(nt_sosresp(sos, f, Fs)));
    ref = [63 -26.2; 100 -19.1; 500 -3.2; 1000 0.0; 2000 1.2];     % IEC 61672 table values (dB)
    for k = 1:size(ref,1)
        chk(sprintf('A-weight at %4d Hz = %+5.1f dB (+/-0.5)', ref(k,1), ref(k,2)), ...
            abs(g(ref(k,1)) - ref(k,2)) <= 0.5, sprintf('got %+.2f dB', g(ref(k,1))));
    end
    fprintf('  NOTE: the handbook text says "+1.2 dB at 1 kHz / -26.2 dB at 100 Hz". The true IEC values\n');
    fprintf('        are +1.2 dB at 2 kHz and -26.2 dB at 63 Hz (0 dB at 1 kHz, -19.1 dB at 100 Hz).\n');
    f = logspace(log10(20), log10(3900), 200);  G = arrayfun(g, f);
    fig = nt_newfig();
    semilogx(f, G, 'b', 'LineWidth', 1.6); hold on; grid on; semilogx(ref(:,1), ref(:,2), 'ro', 'MarkerFaceColor', 'r');
    xlabel('Frequency (Hz)'); ylabel('Gain (dB)'); legend('Our 6th-order IIR (3 biquads)', 'IEC 61672 points', 'Location', 'southeast');
    title('S2-2  A-weighting filter response'); nt_saveplot(fig, 'S2_2_a_weighting');
end

% ---------------------------------------------------------------------------
function s2_3()
% S2-3  Rolling 1-second Leq and an STFT with spectral centroid.
    fprintf('\nS2-3  Leq and STFT features\n');
    Fs = 8000;
    p = sqrt(2)*1.0*sin(2*pi*1000*(0:Fs-1)'/Fs);                   % 1 Pa RMS tone
    chk('Calibration: 1 Pa RMS = 94 dB SPL', abs(nt_leq(p) - 93.98) < 0.05, ...
        sprintf('%.2f dB', nt_leq(p)));
    T = 10;  t = (0:T*Fs-1)'/Fs;
    [bl, al] = nt_butter2lp(150, Fs);
    rumble = filter(bl, al, randn(size(t)));  rumble = 0.05*rumble/std(rumble);   % engine rumble (low)
    seg  = t >= 5 & t < 8;                                          % tyre/brake hiss from 5 s to 8 s
    w    = randn(size(t));
    [b2, a2] = nt_butter2lp(2000, Fs);
    hiss = (w - filter(b2, a2, w)) .* seg;                          % white noise minus its low part = high band
    p    = rumble + 0.04*hiss/std(hiss(seg));
    sos = nt_aweight(Fs);  pA = nt_sosfilt(sos, p);
    L1 = zeros(T,1);
    for k = 1:T, L1(k) = nt_leq(pA((k-1)*Fs + (1:Fs))); end
    [S, f, tt] = nt_stft(p, Fs, 512, 256);
    cen = sum(S .* repmat(f, 1, size(S,2))) ./ sum(S);               % spectral centroid per frame
    hf  = sum(S(f > 2500, :).^2) ./ sum(S.^2);                        % energy ratio above 2.5 kHz
    quiet = tt < 4;  noisy = tt > 5.5 & tt < 7.5;
    chk('Leq,1s is finite and sensible (30..90 dBA)', all(L1 > 30 & L1 < 90), sprintf('%.1f to %.1f dBA', min(L1), max(L1)));
    chk('STFT frame count = floor((N-512)/256)+1', size(S,2) == floor((numel(p)-512)/256)+1, sprintf('%d frames', size(S,2)));
    chk('Centroid is higher during the hiss', mean(cen(noisy)) > 3*mean(cen(quiet)), ...
        sprintf('%.0f Hz vs %.0f Hz', mean(cen(noisy)), mean(cen(quiet))));
    chk('High-frequency ratio jumps during the hiss', mean(hf(noisy)) > 10*mean(hf(quiet)) , ...
        sprintf('%.2f vs %.4f', mean(hf(noisy)), mean(hf(quiet))));
    fig = nt_newfig();
    subplot(3,1,1); imagesc(tt, f, 20*log10(S+1e-6)); axis xy; ylabel('Hz'); title('S2-3  STFT (Hann 512, 50% overlap)');
    subplot(3,1,2); plot(tt, cen, 'b'); hold on; grid on; plot(tt, 2500*ones(size(tt)), 'r--'); ylabel('Centroid (Hz)');
    subplot(3,1,3); stairs(0:T, [L1; L1(end)], 'k', 'LineWidth', 1.4); xlim([0 T]); grid on; xlabel('Time (s)'); ylabel('L_{eq,1s} (dBA)');
    nt_saveplot(fig, 'S2_3_stft_leq');
end

% ---------------------------------------------------------------------------
function s2_4()
% S2-4  Siren detector: how much of the energy sits in 600-1000 Hz? + Schmitt latch.
    fprintf('\nS2-4  Emergency siren detection\n');
    Fs = 8000;  T = 24;  t = (0:T*Fs-1)'/Fs;
    [bl, al] = nt_butter2lp(150, Fs);
    rumble = filter(bl, al, randn(size(t)));  rumble = rumble/std(rumble);
    gain = 0.3 + 1.2*(t > 2 & t < 7);                       % loud diesel bus accelerates at 2-7 s (NO siren)
    x = gain.*rumble + 0.01*randn(size(t));
    sirenOn = (t >= 10 & t < 18);                            % siren from 10 s to 18 s
    fi = 800 + 150*sin(2*pi*0.5*t);                          % wail sweeps 650..950 Hz at 0.5 Hz
    ph = 2*pi*cumsum(fi)/Fs;
    x = x + 0.8*sin(ph).*sirenOn;
    [S, f, tt] = nt_stft(x, Fs, 512, 256);
    Etot = sum(S.^2);  Eband = sum(S(f >= 600 & f <= 1000, :).^2);
    eta = Eband ./ Etot;
    flag = nt_schmitt(eta, 0.55, 0.35);
    busWin = tt > 2.5 & tt < 6.5;  sirWin = tt > 10.5 & tt < 17.5;  outside = tt < 9.5 | tt > 18.5;
    onset = tt(find(flag, 1));
    chk('ZERO false triggers on the diesel bus rumble', ~any(flag(busWin)), sprintf('max eta there = %.2f', max(eta(busWin))));
    chk('Siren flag latched for the whole siren (no chatter)', all(flag(sirWin)) , sprintf('on for %.0f%% of siren frames', 100*mean(flag(sirWin))));
    chk('No flag outside the siren', ~any(flag(outside)));
    chk('Detected within 1 s of siren start', onset >= 10 && onset < 11, sprintf('flag rises at %.2f s', onset));
    fig = nt_newfig();
    plot(tt, eta, 'b'); hold on; grid on; plot(tt, flag, 'r', 'LineWidth', 1.8);
    plot([0 T], [.55 .55], 'k--'); plot([0 T], [.35 .35], 'k:');
    xlabel('Time (s)'); ylabel('\eta and siren flag'); legend('\eta (600-1000 Hz energy ratio)', 'siren flag', '\gamma_H', '\gamma_L');
    title('S2-4  Siren detection with hysteresis'); nt_saveplot(fig, 'S2_4_siren_detection');
end

% ---------------------------------------------------------------------------
function s2_5()
% S2-5  Export SPL / Leq / siren flag and compare Lden with the NoiseLab level.
    fprintf('\nS2-5  Acoustic telemetry export and NoiseLab benchmark\n');
    Fs = 8000;  T = 60;  t = (0:T*Fs-1)'/Fs;
    [bl, al] = nt_butter2lp(900, Fs);
    p = filter(bl, al, randn(size(t)));  p = p .* (1 + 0.4*sin(2*pi*0.07*t));      % traffic noise
    sos = nt_aweight(Fs);  pA = nt_sosfilt(sos, p);
    pA = pA * 10^((66.5 - nt_leq(pA))/20);            % calibrate: daytime level 66.5 dBA (simulated)
    spl100 = zeros(T*10, 1);
    for k = 1:T*10, spl100(k) = nt_leq(pA((k-1)*800 + (1:800))); end   % 100 ms values
    leq1 = zeros(T, 1);
    for k = 1:T, leq1(k) = nt_leq(pA((k-1)*Fs + (1:Fs))); end
    Lday = nt_leq(pA);  Le = Lday - 3;  Ln = Lday - 10;                 % assumed evening / night
    Lden = 10*log10(12/24*10^(Lday/10) + 4/24*10^((Le+5)/10) + 8/24*10^((Ln+10)/10));
    Lt = 60;  Ltest = 10*log10(12/24*10^(Lt/10) + 4/24*10^((Lt+5)/10) + 8/24*10^((Lt+10)/10));
    chk('Lden formula: constant 60 dB all day -> 66.4 dB', abs(Ltest - 66.4) < 0.05, sprintf('%.2f dB', Ltest));
    chk('Lday inside the 65-68 dBA NoiseLab window (SIMULATED recording)', Lday >= 65 && Lday <= 68, ...
        sprintf('Lday = %.1f dBA, Lden = %.1f dBA', Lday, Lden));
    fprintf('  NOTE: signal is simulated and scaled to ~66.5 dBA. With a real recording, compare Lday to NoiseLab.\n');
    t0 = [2026 10 2 12 0 0];                                        % record start time (UTC)
    c = struct('xmin', 20, 'xmax', 140, 'maxrate', 200);        % SPL_DBA_100MS limits (dBA, dBA/s)
    n  = 100;  tk = (0:n-1)'*0.1;
    fl = nt_qflags(spl100(1:n), c.xmin, c.xmax, c.maxrate, 0.1);
    R1 = nt_records('SPL_DBA_100MS', 'dBA', t0, tk, spl100(1:n), spl100(1:n), fl);
    R2 = nt_records('LEQ_1S_DBA', 'dBA', t0, (0:9)', leq1(1:10), leq1(1:10), []);
    R3 = nt_records('EVENT_SIREN_FLAG', 'flag', t0, (0:9)', zeros(10,1), zeros(10,1), []);
    R  = [R1; R2; R3];
    d  = nt_outdir();
    txt = nt_exportjson(fullfile(d, 'S2_telemetry.json'), 2, R);
    nt_exportcsv(fullfile(d, 'S2_telemetry.csv'), 2, R);
    [ok, msg] = nt_validate(txt);
    chk('JSON matches Sensor Grid schema 1.0', ok, msg);
    fig = nt_newfig();
    subplot(3,1,1); plot(tk, spl100(1:n), 'b'); grid on; ylabel('dBA'); title('S2-5  Exported SPL\_DBA\_100MS (first 10 s)');
    subplot(3,1,2); stairs((0:T-1)', leq1); grid on; ylabel('dBA'); title('1-second Leq over 60 s');
    subplot(3,1,3); bar([Lday Le Ln Lden]); set(gca, 'XTickLabel', {'Lday','Levening','Lnight','Lden'}); grid on; ylabel('dBA');
    title(sprintf('Day/evening/night levels and Lden = %.1f dBA (simulated)', Lden)); nt_saveplot(fig, 'S2_5_export_benchmark');
end

% ===========================================================================
% Local helper functions (replace the course +songdo package so this file runs on its own)
% ===========================================================================
function chk(name, ok, detail)
% Print PASS/FAIL for one check.
if nargin < 3, detail = ''; end
if ok, tag = 'PASS'; else, tag = 'FAIL'; end
fprintf('  [%s] %s', tag, name);
if ~isempty(detail), fprintf('   (%s)', detail); end
fprintf('\n');
end

function [b, a] = nt_notch(f0, Fs, r)
% 2nd-order IIR notch at f0 with pole radius r (unity gain at DC).
w0 = 2*pi*f0/Fs;
b = [1, -2*cos(w0), 1];  a = [1, -2*r*cos(w0), r^2];
b = b*sum(a)/sum(b);
end

function h = nt_fir(N, fc, Fs)
% Causal windowed-sinc low-pass, N odd taps, Hann window, DC gain 1 (row vector).
M = (N-1)/2;  n = (0:N-1) - M;  wc = 2*pi*fc/Fs;  x = wc*n/pi;
sn = ones(size(x));  nz = x ~= 0;  sn(nz) = sin(pi*x(nz))./(pi*x(nz));
h = (wc/pi)*sn .* (0.5 - 0.5*cos(2*pi*(0:N-1)/(N-1)));
h = h/sum(h);
end

function [f, P] = nt_spectrum(x, Fs)
% One-sided amplitude spectrum, Hann window with coherent-gain correction (a sine of amplitude A shows A).
x = x(:);  N = numel(x);
w = 0.5 - 0.5*cos(2*pi*(0:N-1)'/N);                  % periodic Hann
X = fft(x.*w);
P = abs(X(1:floor(N/2)+1))/(N*mean(w));
P(2:end-1) = 2*P(2:end-1);
f = (0:floor(N/2))'*Fs/N;
end

function sos = nt_aweight(Fs)
% IEC 61672 A-weighting as 3 biquads (6th order) via bilinear transform, 0 dB at 1 kHz.
w1 = 2*pi*20.598997;  w2 = 2*pi*107.65265;  w3 = 2*pi*737.86223;  w4 = 2*pi*12194.217;
sos = [ nt_bil([1 0 0],    [1 2*w1 w1^2],  Fs);
        nt_bil([1 0 0],    [1 w2+w3 w2*w3], Fs);
        nt_bil([0 0 w4^2], [1 2*w4 w4^2],  Fs) ];
g = abs(nt_sosresp(sos, 1000, Fs));
sos(1,1:3) = sos(1,1:3)/g;
end

function row = nt_bil(nu, de, Fs)
% bilinear transform of (n2 s^2 + n1 s + n0)/(d2 s^2 + d1 s + d0) -> [b0 b1 b2 1 a1 a2]
c = 2*Fs;
bz = [nu(1)*c^2 + nu(2)*c + nu(3),  -2*nu(1)*c^2 + 2*nu(3),  nu(1)*c^2 - nu(2)*c + nu(3)];
az = [de(1)*c^2 + de(2)*c + de(3),  -2*de(1)*c^2 + 2*de(3),  de(1)*c^2 - de(2)*c + de(3)];
row = [bz/az(1), 1, az(2)/az(1), az(3)/az(1)];
end

function H = nt_sosresp(sos, f, Fs)
% Complex frequency response of a biquad cascade at frequency f (Hz).
z1 = exp(-1j*2*pi*f/Fs);  H = 1;
for k = 1:size(sos,1)
    H = H*(sos(k,1) + sos(k,2)*z1 + sos(k,3)*z1^2)/(1 + sos(k,5)*z1 + sos(k,6)*z1^2);
end
end

function y = nt_sosfilt(sos, x)
% Apply a biquad cascade (causal).
y = x;
for k = 1:size(sos,1), y = filter(sos(k,1:3), [1 sos(k,5:6)], y); end
end

function L = nt_leq(p)
% Equivalent level, p0 = 20 uPa.
L = 10*log10(mean(p(:).^2)/(20e-6)^2);
end

function [b, a] = nt_butter2lp(fc, Fs)
% 2nd-order Butterworth low-pass (RBJ biquad, Q = 1/sqrt(2)).
w0 = 2*pi*fc/Fs;  al = sin(w0)/(2/sqrt(2));  c = cos(w0);
b = [(1-c)/2, 1-c, (1-c)/2];  a = [1+al, -2*c, 1-al];
b = b/a(1);  a = a/a(1);
end

function [S, f, tt] = nt_stft(x, Fs, Nw, hop)
% STFT magnitude, Hann window. S: (Nw/2+1) x frames, f: column, tt: frame centre times (row).
x = x(:);  nf = floor((numel(x)-Nw)/hop) + 1;
w = 0.5 - 0.5*cos(2*pi*(0:Nw-1)'/Nw);
S = zeros(Nw/2+1, nf);
for m = 1:nf
    seg = x((m-1)*hop + (1:Nw)).*w;
    X = fft(seg);
    S(:,m) = abs(X(1:Nw/2+1))/(sum(w)/2);
end
f = (0:Nw/2)'*Fs/Nw;
tt = ((0:nf-1)*hop + Nw/2)/Fs;
end

function s = nt_schmitt(x, gH, gL)
% Dual-threshold latch (handbook eq. 14). Output has the same shape as x.
s = zeros(size(x));  st = 0;
for k = 1:numel(x)
    if x(k) >= gH, st = 1; elseif x(k) <= gL, st = 0; end
    s(k) = st;
end
end

function fig = nt_newfig()
fig = figure('Color', 'w', 'WindowStyle', 'docked');
end

function nt_saveplot(fig, name)
set(fig, 'Name', strrep(strrep(name, 'S2_', 'S2-'), '_', ' '));
saveas(fig, fullfile(nt_outdir(), [name '.png']));
end

function d = nt_outdir()
% <project root>/outputs  (this file lives in <project root>/matlab)
d = fullfile(fileparts(fileparts(mfilename('fullpath'))), 'outputs');
if ~exist(d, 'dir'), mkdir(d); end
end

function q = nt_qflags(x, xmin, xmax, maxrate, dt)
% Handbook eq. 15 quality flags (column cell array).
x = x(:);  q = repmat({'GOOD'}, numel(x), 1);
for k = 1:numel(x)
    if isnan(x(k)), q{k} = 'DROPOUT';
    elseif x(k) < xmin || x(k) > xmax, q{k} = 'OUT_OF_RANGE';
    elseif k > 1 && abs(x(k) - x(k-1))/dt > maxrate, q{k} = 'SUSPECT_JUMP';
    end
end
end

function R = nt_records(chan, unit, t0, tk, raw, filt, flags)
% Sensor Grid records. t0 = [y m d H M S] (UTC), tk = seconds since t0 (less than one day).
n = numel(tk);  if isempty(flags), flags = repmat({'GOOD'}, n, 1); end
R = repmat(struct('timestamp', '', 'channel', chan, 'raw_value', 0, 'filtered_value', 0, 'unit', unit, 'quality_flag', 'GOOD'), n, 1);
for k = 1:n
    ms = round(tk(k)*1000) + round(1000*(t0(4)*3600 + t0(5)*60 + t0(6)));
    sec = floor(ms/1000);  hh = floor(sec/3600);  mi = floor(mod(sec,3600)/60);  ss = mod(sec,60);
    R(k).timestamp = sprintf('%04d-%02d-%02dT%02d:%02d:%02d.%03dZ', t0(1), t0(2), t0(3), hh, mi, ss, mod(ms,1000));
    R(k).raw_value = round(raw(k)*1000)/1000;
    R(k).filtered_value = round(filt(k)*1000)/1000;
    R(k).quality_flag = flags{k};
end
end

function txt = nt_exportjson(file, ~, R)
% Write the S2 packet (Sensor Grid schema 1.0) and return the JSON text.
gen = datetime('now', 'TimeZone', 'UTC');  gen.Format = 'yyyy-MM-dd''T''HH:mm:ss''Z''';
pkt = struct('schema_version', '1.0', 'generated_at', char(gen), 'station_id', 'STATION_TECHNOPARK_ACOUSTIC', ...
             'latitude', 37.3820, 'longitude', 126.6560, 'records', R, 'synthetic_data', true);
txt = jsonencode(pkt, 'PrettyPrint', true);
fid = fopen(file, 'w');  assert(fid >= 0, 'Cannot write %s', file);
fprintf(fid, '%s', txt);  fclose(fid);
end

function nt_exportcsv(file, ~, R)
writetable(struct2table(R), file);
end

function [ok, msg] = nt_validate(txt)
% Minimal Sensor Grid schema 1.0 check.
ok = true;  msg = 'schema 1.0 OK';
try
    d = jsondecode(txt);
    need = {'timestamp','channel','raw_value','filtered_value','unit','quality_flag'};
    flags = {'GOOD','DROPOUT','OUT_OF_RANGE','SUSPECT_JUMP'};
    if ~strcmp(d.schema_version, '1.0'), ok = false; msg = 'schema_version'; return; end
    if ~all(isfield(d, {'generated_at','station_id','latitude','longitude','records'})), ok = false; msg = 'packet fields'; return; end
    R = d.records;  if iscell(R), R = [R{:}]; end
    if ~all(ismember(need, fieldnames(R))), ok = false; msg = 'record fields'; return; end
    if ~all(ismember({R.quality_flag}, flags)), ok = false; msg = 'quality_flag'; return; end
    msg = sprintf('%d records, schema 1.0 OK', numel(R));
catch ME
    ok = false;  msg = ME.message;
end
end
