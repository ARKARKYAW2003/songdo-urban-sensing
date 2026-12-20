function ok = run_all_tests()
% RUN_ALL_TESTS  Automated preflight and unit verification suite (handbook sec. 6.3, 10 checks).
%   >> cd matlab/tests
%   >> run_all_tests
% Returns true when every check passes. Works in MATLAB (R2023b+) and in GNU Octave 8+.
% Checks 3, 5, 8 call the real static methods of SongdoSensorApp (the same code the instrument runs).
here = fileparts(mfilename('fullpath'));
addpath(fileparts(here));                       % matlab/ (songdo_registry, songdo_tasks)
addpath(fullfile(fileparts(here), 'apps'));     % matlab/apps (SongdoSensorApp)
root = fileparts(fileparts(here));              % project root
tests = {
  'Station and channel registry (5 stations, 20 channels)', @() t_registry();
  'Haversine distance accuracy across Songdo coordinates',  @() t_haversine();
  'Outlier detection and quality-flag assignment',          @() t_flags();
  'Quantization noise variance and 6.02B+1.76 dB SQNR',     @() t_sqnr();
  'FIR coefficient symmetry and linear phase',              @() t_fir();
  'Causal block streaming equals batch filtering',          @() t_stream();
  'ZOH analytical step response stability (|a| < 1)',       @() t_zoh();
  'One-sided FFT amplitude with Hann coherent-gain fix',    @() t_fft();
  'Dual-threshold hysteresis state latching',               @() t_hyst();
  'Sensor Grid JSON export schema validity',                @() t_schema(root) };
n = size(tests, 1);  pass = false(n, 1);
fprintf('\n=== Songdo Urban Sensing: automated preflight (%d checks) ===\n', n);
for i = 1:n
    try
        [pass(i), msg] = tests{i,2}();
    catch err
        pass(i) = false;  msg = ['error: ' err.message];
    end
    fprintf('%2d  %-4s %-58s %s\n', i, ternary(pass(i), 'PASS', 'FAIL'), tests{i,1}, msg);
end
fprintf('=== %d / %d passed ===\n', nnz(pass), n);
ok = all(pass);
end

function s = ternary(c, a, b)
if c, s = a; else, s = b; end
end

% ---------------------------------------------------------------- 1 registry
function [ok, msg] = t_registry()
R = songdo_registry();
nch = sum(arrayfun(@(s) numel(s.channels), R));
ids = {R.id};
names = {};
good = true;
for i = 1:numel(R)
    c = R(i).channels;
    for k = 1:numel(c)
        names{end+1} = c{k}.name; %#ok<AGROW>
        good = good && c{k}.Fs > 0 && c{k}.fc > 0 && c{k}.fc < c{k}.Fs/2 && ~isempty(c{k}.unit);
    end
end
inBox = all([R.lat] > 37.37 & [R.lat] < 37.41 & [R.lon] > 126.62 & [R.lon] < 126.67);
ok = numel(R) == 5 && nch == 20 && numel(unique(ids)) == 5 && numel(unique(names)) == nch && good && inBox;
msg = sprintf('%d stations, %d channels', numel(R), nch);
end

% ------------------------------------------------------------- 2 haversine
function [ok, msg] = t_haversine()
R = songdo_registry();
d1deg = hav(0, 0, 1, 0);                                   % one degree of latitude is 111.19 km
e1 = abs(d1deg - 111195)/111195;
sym = abs(hav(R(1).lat, R(1).lon, R(2).lat, R(2).lon) - hav(R(2).lat, R(2).lon, R(1).lat, R(1).lon));
self0 = hav(R(1).lat, R(1).lon, R(1).lat, R(1).lon);
D = zeros(5);
for i = 1:5, for j = 1:5, D(i,j) = hav(R(i).lat, R(i).lon, R(j).lat, R(j).lon); end, end
off = D(~eye(5));
ok = e1 < 1e-3 && sym < 1e-6 && self0 == 0 && all(off > 300 & off < 6000);
msg = sprintf('1 deg lat = %.1f km, stations %.0f to %.0f m apart', d1deg/1000, min(off), max(off));
end

function d = hav(lat1, lon1, lat2, lon2)
Re = 6371000;  p1 = lat1*pi/180;  p2 = lat2*pi/180;
a = sin((p2-p1)/2)^2 + cos(p1)*cos(p2)*sin((lon2-lon1)*pi/360)^2;
d = 2*Re*asin(min(1, sqrt(a)));
end

% ---------------------------------------------------------- 3 quality flags
function [ok, msg] = t_flags()
c = struct('xmin', 0, 'xmax', 100, 'jump', 10);
x    = [50  NaN  150  -5   51   70  71];
prev = [NaN 50   NaN  NaN  50   51  70];
want = {'GOOD', 'DROPOUT', 'OUT_OF_RANGE', 'OUT_OF_RANGE', 'GOOD', 'SUSPECT_JUMP', 'GOOD'};
got = cell(size(want));
for k = 1:numel(x), got{k} = SongdoSensorApp.qualityFlag(x(k), prev(k), c); end
ok = isequal(got, want);
msg = sprintf('%d of %d cases match', sum(strcmp(got, want)), numel(want));
end

% ----------------------------------------------------------------- 4 SQNR
function [ok, msg] = t_sqnr()
N = 2^18;  n = (0:N-1)';  Vfs = 3.3;  ok = true;  msg = '';
for B = [8 12 16]
    q = Vfs/2^B;
    x = (Vfs/2 - q)*sin(2*pi*0.0123456789*n + 0.3);          % stays inside the ADC range
    e = q*round(x/q) - x;
    sq = 10*log10(mean(x.^2)/mean(e.^2));
    rng_seed(3);  u = (Vfs/2 - q)*(2*rand(N, 1) - 1);          % broadband input for the variance test (Bennett condition)
    vr = mean((q*round(u/q) - u).^2)/(q^2/12);
    th = 6.02*B + 1.76;
    ok = ok && abs(vr - 1) < 0.05 && abs(sq - th) < 1.0;
    msg = [msg sprintf('B=%d: %.1f dB (theory %.1f), var ratio %.3f; ', B, sq, th, vr)]; %#ok<AGROW>
end
end

% ------------------------------------------------------------------ 5 FIR
function [ok, msg] = t_fir()
N = 51;  Fs = 200;  fc = 15;
b = SongdoSensorApp.windowedSinc(N, fc, Fs);
sym = max(abs(b - fliplr(b)));
nfft = 4096;  H = fft(b, nfft);  k = 1:(nfft/2);   % phase of the causal filter
w = 2*pi*(k-1)/nfft;
ph = unwrap(angle(H(k)));
lin = ph + w*(N-1)/2;                               % should be 0 (or a pi step) in the pass-band
pb = k(w < 2*pi*fc/Fs*0.8);
dev = max(abs(lin(pb)));
dc = sum(b);
ok = sym < 1e-12 && dev < 1e-6 && abs(dc - 1) < 1e-12 && mod(N, 2) == 1;
msg = sprintf('symmetry %.1e, phase deviation %.1e rad, delay %d samples', sym, dev, (N-1)/2);
end

% -------------------------------------------------------------- 6 streaming
function [ok, msg] = t_stream()
rng_seed(7);  Fs = 200;  L = 10;  nBlocks = 60;
b = SongdoSensorApp.windowedSinc(51, 15, Fs);
x = 3 + sin(2*pi*2*(0:L*nBlocks-1)'/Fs) + 0.3*randn(L*nBlocks, 1);
yb = filter(b, 1, x);                                          % batch reference
zi = zeros(numel(b)-1, 1);  ys = zeros(size(x));  yr = zeros(size(x));
for k = 1:nBlocks
    idx = (k-1)*L + (1:L);
    [ys(idx), zi] = filter(b, 1, x(idx), zi);                  % state carried (the correct way)
    yr(idx) = filter(b, 1, x(idx));                            % state reset (the wrong way)
end
e1 = max(abs(ys - yb));  e2 = max(abs(yr - yb));
ok = e1 < 1e-12 && e2 > 1e-3;
msg = sprintf('state carried: max error %.1e, state reset: %.2f', e1, e2);
end

% ------------------------------------------------------------------- 7 ZOH
function [ok, msg] = t_zoh()
cases = [0.8 1/200 2.5;      % S1-1 PIR
         12  1      1.0;     % S3-1 PT100 with thermowell
         30  1      1.0];    % S4-2 NDIR chamber
ok = true;
for i = 1:size(cases, 1)
    tau = cases(i,1);  Ts = cases(i,2);  K = cases(i,3);
    a = exp(-Ts/tau);  bb = K*(1 - a);
    ok = ok && a > 0 && a < 1 && abs(bb/(1 - a) - K) < 1e-12;
end
a1 = exp(-0.005/0.8);  b1 = 2.5*(1 - a1);
ok = ok && abs(a1 - 0.99377) < 1e-5 && abs(b1 - 0.01557) < 1e-5;
tr = 0.8*log(9);  ts = 4*0.8;
ok = ok && abs(tr - 1.76) < 0.01 && abs(ts - 3.2) < 1e-12;
msg = sprintf('S1-1: a = %.5f, b = %.5f, tr = %.2f s, ts = %.1f s', a1, b1, tr, ts);
end

% -------------------------------------------------------------------- 8 FFT
function [ok, msg] = t_fft()
Fs = 1000;  N = 1024;  A = 2.0;  k0 = 64;  f0 = k0*Fs/N;       % bin-centered sine
n = (0:N-1)';  x = A*sin(2*pi*f0*n/Fs) + 0.5;                 % amplitude 2.0 plus DC 0.5
[f, P] = SongdoSensorApp.spectrum(x, Fs);
[pk, i] = max(P(3:end));  i = i + 2;                           % skip the DC bins
ok = abs(pk - A)/A < 0.01 && abs(f(i) - f0) < Fs/N && abs(P(1) - 0.5) < 0.02;
msg = sprintf('peak %.3f at %.1f Hz (expected %.1f at %.1f Hz)', pk, f(i), A, f0);
end

% ---------------------------------------------------------- 9 hysteresis
function [ok, msg] = t_hyst()
gH = 0.75;  gL = 0.20;
t = (0:999)';
x = 0.475 + 0.2*sin(2*pi*t/7);                 % chatters between 0.275 and 0.675: never crosses either threshold
x(300:320) = 0.9;                              % one clean event (0.9 > gH)
x(321:340) = 0.475 + 0.2*sin(2*pi*(321:340)'/7);   % back to the chatter band: the state must stay latched
x(341:350) = 0.05;                             % below gL: released
s = schmitt(x, gH, gL);
edges = sum(abs(diff(s)));
ok = s(299) == 0 && s(300) == 1 && all(s(300:340) == 1) && s(341) == 0 && edges == 2;
msg = sprintf('%d edges for one event, latched while between thresholds', edges);
end

function s = schmitt(x, gH, gL)
s = zeros(size(x));  st = 0;
for n = 1:numel(x)
    if x(n) >= gH, st = 1; elseif x(n) <= gL, st = 0; end
    s(n) = st;
end
end

% ------------------------------------------------------------- 10 schema
function [ok, msg] = t_schema(root)
R = songdo_registry();
files = {};
for t = 1:5, files{end+1} = fullfile(root, 'telemetry', sprintf('S%d_telemetry.json', t)); end %#ok<AGROW>
need = {'timestamp', 'channel', 'raw_value', 'filtered_value', 'unit', 'quality_flag'};
okFlags = {'GOOD', 'DROPOUT', 'OUT_OF_RANGE', 'SUSPECT_JUMP'};
tsPat = '^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}\.\d{3}Z$';
ok = true;  total = 0;  msg = '';
for t = 1:5
    f = files{t};
    if ~exist(f, 'file'), ok = false; msg = ['missing ' f]; return; end
    d = jsondecode(fileread(f));
    r = d.records;  if iscell(r), r = [r{:}]; end
    st = R(t);
    chNames = cellfun(@(c) c.name, st.channels, 'UniformOutput', false);
    ok = ok && strcmp(d.schema_version, '1.0') && strcmp(d.station_id, st.id) ...
        && abs(d.latitude - st.lat) < 1e-4 && abs(d.longitude - st.lon) < 1e-4 ...
        && all(ismember(need, fieldnames(r))) && all(ismember({r.quality_flag}, okFlags)) ...
        && all(ismember({r.channel}, chNames)) && ~any(cellfun(@isempty, regexp({r.timestamp}, tsPat, 'once')));
    total = total + numel(r);
end
msg = sprintf('5 packets, %d records valid', total);
end

function rng_seed(s)
if exist('OCTAVE_VERSION', 'builtin'), randn('state', s); rand('state', s); else, rng(s); end
end
