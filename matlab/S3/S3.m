%% S3.m - Team S3: Micro-Weather @ Central Park canal (Songdo) - with REAL KMA data
%  Base MATLAB only (R2023b+).  Run:  >> S3
%  Put a KMA ASOS CSV from data.kma.go.kr (인천 112, 분 or 시간 data) in this folder.
%  The real KMA values are used as the "true" weather. The code adds what a real
%  sensor does (lag, noise, spikes, turbulence), filters it, and compares with KMA.
%  Results go to the folder ./S3_output

clear; clc; close all; rng(42);
cd(fileparts(mfilename('fullpath')));          % work in the folder where S3.m is saved
out = 'S3_output';  if ~exist(out, 'dir'), mkdir(out); end
ST = struct('id', 'STATION_CENTRAL_PARK_WEATHER', 'lat', 37.3930, 'lon', 126.6345, 'h', 6.2);
H_KMA    = 68.5;  % Incheon ASOS (112) barometer height (m) - confirm in KMA 지점정보 (노장해발고도)
KMA_FILE = '';    % empty = newest OBS_ASOS*.csv in this folder (or kma_asos_reference.csv)
Ts = 1;

%% ---------------- Load the real KMA data ----------------
K  = read_kma(KMA_FILE);
sK = seconds(K.time - K.time(1));              % seconds since the first KMA sample
T  = floor(sK(end)/600)*600;                   % record length (s), whole 10-min blocks
t  = (0:T-1)';                                 % 1 Hz time axis
nM = T/60;                                     % number of minutes
fprintf('KMA data: %s | %d rows | %s to %s (every %g min)\n', K.file, numel(sK), ...
        char(K.time(1)), char(K.time(end)), median(diff(sK))/60);
if ~isempty(K.synth)
    fprintf('  NOTE: no %s in this KMA file -> constant values used. Download 습도/바람 too.\n', ...
            strjoin(K.synth, ' and '));
end
x_real  = interp1(sK, K.temp, t, 'pchip');                       % real temperature, 1 Hz
rh_true = min(100, max(0, interp1(sK, K.rh, t, 'pchip')));       % real humidity, 1 Hz

%% ---------------- S3-1: PT100 thermal lag + compensation ----------------
tau = 12;  Ks = 1;
a = exp(-Ts/tau);  b = Ks*(1 - a);             % exact ZOH:  y[n] = a*y[n-1] + b*x[n-1]
g  = tau/Ts;                                   % eq. 42: x = y + (tau/Ts)*(y[n]-y[n-1])
af = exp(-Ts/1.0);                             % 3-pole lowpass, each pole tau_f = 1 s
bc = [1+g, -g]*(1 - af)^3;
ac = poly([af af af]);
[~, z1] = filter(bc, ac, ones(200,1));         % steady-state filter state for a 1 degC level

% (a) Spec test: 5 degC cold-front plunge, 20 -> 15 degC at t = 600 s
t1 = (0:1199)';
x_step = 20 - 5*(t1 >= 600);
y_step = filter([0 b], [1 -a], x_step, 20);    % zi = 20 -> sensor starts settled at 20 degC
y_stepn = y_step + 0.02*randn(size(t1));
c_stepn = filter(bc, ac, y_stepn, 20*z1);
d_raw  = delay63(t1, y_step, 600, 20, 15);
d_comp = delay63(t1, filter(bc, ac, y_step, 20*z1), 600, 20, 15);

% (b) Same sensor and compensator on the REAL KMA temperature
y_clean = filter([0 b], [1 -a], x_real, x_real(1));
y_real  = y_clean + 0.02*randn(T,1);           % measured PT100 output (with noise)
x_comp  = filter(bc, ac, y_real, x_real(1)*z1);
lag_raw  = max(abs(y_clean - x_real));
lag_comp = max(abs(filter(bc, ac, y_clean, x_real(1)*z1) - x_real));

zs = x_real(1)*z1;  ys = zeros(T,1);           % real-time test: 10-sample blocks
for k = 1:10:T
    i = k:k+9;
    [ys(i), zs] = filter(bc, ac, y_real(i), zs);   % keep the filter state between blocks
end

fprintf('\nS3-1  a = %.5f, b = %.5f, DC gain = %.3f, rise time (theory) = %.2f s\n', ...
        a, b, b/(1-a), tau*log(9));
fprintf('      step test 63%% delay: %.1f s -> %.1f s  (%.0f%% reduction, need >= 65%%)\n', ...
        d_raw, d_comp, 100*(1 - d_comp/d_raw));
fprintf('      real data: max lag error %.3f -> %.3f degC, noise %.3f -> %.3f degC\n', ...
        lag_raw, lag_comp, std(y_real - y_clean), std(x_comp - filter(bc, ac, y_clean, x_real(1)*z1)));
fprintf('      block streaming vs batch: max difference %.1e\n', max(abs(ys - x_comp)));

%% ---------------- S3-2: wind vector averaging + gust ----------------
Fs = 10;  tw = (0:T*Fs-1)'/Fs;
uK = -K.ws.*sind(K.wd);  vK = -K.ws.*cosd(K.wd);          % KMA wind -> east (u) / north (v)
u0 = interp1(sK, uK, tw);  v0 = interp1(sK, vK, tw);      % real mean wind at 10 Hz
s0 = max(hypot(u0, v0), eps);
turb = filter(1, [1 -0.95], randn(numel(tw), 2))*sqrt(1 - 0.95^2);   % unit turbulence
sig  = 0.2*max(s0, 0.5);                                  % 20 % turbulence intensity
inT  = sK <= T - 10;
[wsMax, iM] = max(K.ws.*inT);                             % gust where KMA wind is strongest
gst = 1.5*max(wsMax, 1)*exp(-((tw - sK(iM))/1.5).^2);
u = u0 + sig.*turb(:,1) + gst.*u0./s0;
v = v0 + sig.*turb(:,2) + gst.*v0./s0;
spd = hypot(u, v);

U1 = mean(reshape(u, 600, []))';  V1 = mean(reshape(v, 600, []))';   % 1-min vector means
ws1 = hypot(U1, V1);  wd1 = mod(atan2d(-U1, -V1), 360);  % FROM-direction (KMA convention)
tm_s = (30:60:T)';                                        % minute centres (s)
uR = interp1(sK, uK, tm_s);  vR = interp1(sK, vK, tm_s);
wsR = hypot(uR, vR);  wdR = mod(atan2d(-uR, -vR), 360);  % KMA value at each minute
ok  = wsR >= 0.5;                                         % direction undefined in calm air
s3  = movmean(spd, [29 0]);                               % causal 3-s running mean
[gust, ig] = max(s3);                                     % WMO gust
tg = K.time(1) + seconds(tw(ig));  tg.Format = 'HH:mm:ss';

fprintf('\nS3-2  1-min vector mean vs KMA: speed error %.2f m/s, direction error %.1f deg\n', ...
        mean(abs(ws1 - wsR)), mean(abs(mod(wd1(ok) - wdR(ok) + 180, 360) - 180)));
fprintf('      gust %.1f m/s at %s\n', gust, char(tg));

%% ---------------- S3-3: humidity median filter + quality flags ----------------
rh  = rh_true + 0.5*randn(T,1);                           % real humidity + sensor noise
bad = round(linspace(100, T - 100, 23))';  bad = bad(randperm(23));
rh(bad(1:15))   = 100*(rand(15,1) > 0.5);                 % salt-mist spikes to 0 or 100 %
rh(bad(16:end)) = NaN;                                    % dropouts

rh_f = nan(T,1);  flag = repmat("GOOD", T, 1);  last = rh(1);
for n = 1:T
    if isnan(rh(n)),                    flag(n) = "DROPOUT";
    elseif rh(n) < 0 || rh(n) > 100,    flag(n) = "OUT_OF_RANGE";
    elseif abs(rh(n) - last)/Ts > 2,    flag(n) = "SUSPECT_JUMP";   % > 2 %/s
    end
    w = rh(max(1, n-4):n);                                % last 5 samples (causal)
    w = w(~isnan(w) & w >= 0 & w <= 100);
    if ~isempty(w), last = median(w); end
    rh_f(n) = last;
end
fprintf('\nS3-3  flags: %d DROPOUT, %d SUSPECT_JUMP | max error raw %.0f -> filtered %.2f %%RH\n', ...
        sum(flag == "DROPOUT"), sum(flag == "SUSPECT_JUMP"), ...
        max(abs(rh - rh_true)), max(abs(rh_f(6:end) - rh_true(6:end))));

%% ---------------- S3-4: pressure reduction to sea level ----------------
L  = 0.0065;
ex = 9.80665*0.0289644/(8.3144598*L);                     % = 5.256
red = @(P, Tc, h) P .* (1 - L*h./(Tc + 273.15 + L*h)).^(-ex);   % station -> sea level
P0K = red(K.p_sta, K.temp, H_KMA);                        % our formula on real KMA data
fprintf('\nS3-4  correction at 6.2 m: %+.3f hPa (expected about +0.74)\n', ...
        red(1013.25, 15, ST.h) - 1013.25);
fprintf('      real KMA check: our sea-level pressure vs KMA, mean error %.3f hPa\n', ...
        mean(abs(P0K - K.p_sea)));

%% ---------------- S3-5: 1-minute Sensor Grid JSON / CSV export ----------------
m60 = @(x) mean(reshape(x, 60, []), 1)';                  % 1-minute mean of a 1 Hz signal
Rg = reshape(rh, 60, []);  Rg(reshape(flag ~= "GOOD", 60, [])) = NaN;
q_rh = minute_flags(reshape(flag, 60, []));
q_ok = repmat("GOOD", nM, 1);

ch = { 'AIR_TEMP_C',       'degC', m60(y_real),                  m60(x_comp), q_ok;
       'REL_HUMIDITY_PCT', '%',    mean(Rg, 1, 'omitnan')',      m60(rh_f),   q_rh;
       'WIND_SPEED_MPS',   'm/s',  mean(reshape(spd, 600, []))', ws1,         q_ok;
       'WIND_DIR_DEG',     'deg',  wd1,                          wd1,         q_ok };

tm = K.time(1) + seconds(tm_s - 30);                      % minute start times (KST)
tm.TimeZone = 'UTC';  tm.Format = 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z''';
ts = cellstr(tm);

rec = struct([]);  k = 0;
for m = 1:nM
    for c = 1:4
        k = k + 1;
        rec(k).timestamp      = ts{m};
        rec(k).channel        = ch{c,1};
        rec(k).raw_value      = round(ch{c,3}(m), 3);
        rec(k).filtered_value = round(ch{c,4}(m), 3);
        rec(k).unit           = ch{c,2};
        rec(k).quality_flag   = char(ch{c,5}(m));
    end
end
gen = datetime('now', 'TimeZone', 'UTC');  gen.Format = 'yyyy-MM-dd''T''HH:mm:ss''Z''';
pkt = struct('schema_version', '1.0', 'generated_at', char(gen), 'station_id', ST.id, ...
             'latitude', ST.lat, 'longitude', ST.lon);
pkt.records = rec;

txt = jsonencode(pkt, 'PrettyPrint', true);
fid = fopen(fullfile(out, 'S3_centralpark_weather.json'), 'w');  fprintf(fid, '%s', txt);  fclose(fid);
writetable(struct2table(rec), fullfile(out, 'S3_centralpark_weather.csv'));

d = jsondecode(txt);                                      % schema check: read it back
R = d.records;
if iscell(R), fl = cellfun(@(s) s.quality_flag, R, 'UniformOutput', false);
else,         fl = {R.quality_flag};  end
okJSON = numel(R) == 4*nM && all(ismember(fl, {'GOOD', 'DROPOUT', 'OUT_OF_RANGE', 'SUSPECT_JUMP'}));

kT  = interp1(sK, K.temp, tm_s);  kRH = interp1(sK, K.rh, tm_s);   % KMA at each minute
fprintf('\nS3-5  %d records written, schema check: %s\n', numel(rec), string(okJSON));
fprintf('      filtered 1-min values vs KMA: temp %.2f degC, RH %.2f %%, wind %.2f m/s\n', ...
        mean(abs(ch{1,4} - kT)), mean(abs(ch{2,4} - kRH)), mean(abs(ws1 - wsR)));

%% ---------------- Figures ----------------
hK = sK/3600;  th = t/3600;  hm = tm_s/3600;              % time axes in hours
start = sprintf('hours from %s KST', char(K.time(1)));

f1 = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S3-1 PT100 Thermal Lag');
plot(t1, x_step, 'k'); hold on; plot(t1, y_stepn, 'Color', [.6 .6 .6]);
plot(t1, c_stepn, 'b', 'LineWidth', 1.3);
xlim([550 750]); grid on; legend('true', 'PT100', 'compensated');
title(sprintf('S3-1 step test: delay %.1f s \\rightarrow %.1f s', d_raw, d_comp));
xlabel('s'); ylabel('\circC');
exportgraphics(f1, fullfile(out, 'S3_1_pt100_lag.png'), 'Resolution', 150);
f1b = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S3-2 Wind Gust');
j = find(abs(tw - tw(ig)) <= 100);
plot(tw(j)/3600, spd(j), 'Color', [.75 .75 .75]); hold on; plot(tw(j)/3600, s3(j), 'b');
plot(tw(ig)/3600, gust, 'rv', 'MarkerFaceColor', 'r');
grid on; legend('10 Hz', '3-s mean', 'gust'); title('S3-2 wind around the strongest gust');
xlabel(start); ylabel('m/s');
exportgraphics(f1b, fullfile(out, 'S3_2_wind_gust.png'), 'Resolution', 150);
f1c = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S3-3 Humidity Median Filter');
plot(th, rh, 'Color', [.75 .75 .75]); hold on; plot(th, rh_f, 'b', 'LineWidth', 1.3);
j = flag == "SUSPECT_JUMP";  plot(th(j), rh(j), 'rx');
grid on; ylim([-5 105]); legend('raw', 'median', 'SUSPECT\_JUMP', 'Location', 'best');
title('S3-3 humidity (real KMA + spikes)'); xlabel(start); ylabel('%');
exportgraphics(f1c, fullfile(out, 'S3_3_humidity_median.png'), 'Resolution', 150);
f1d = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S3-4 Sea-Level Pressure');
plot(hK, K.p_sta, '.-'); hold on; plot(hK, K.p_sea, 'ko'); plot(hK, P0K, 'r', 'LineWidth', 1.3);
grid on; legend('KMA station', 'KMA sea level', 'our sea level', 'Location', 'best');
title('S3-4 pressure (real KMA)'); xlabel(start); ylabel('hPa');
exportgraphics(f1d, fullfile(out, 'S3_4_pressure.png'), 'Resolution', 150);

f2 = figure('Color', 'w', 'WindowStyle', 'docked', 'Name', 'S3-5 Export vs KMA ASOS');
subplot(2,2,1); plot(hm, ch{1,4}, 'b'); hold on; plot(hK, K.temp, 'ko');
grid on; legend('ours (filtered)', 'KMA'); title('Temperature vs KMA'); xlabel(start); ylabel('\circC');
subplot(2,2,2); plot(hm, ch{2,4}, 'b'); hold on; plot(hK, K.rh, 'ko');
grid on; legend('ours (filtered)', 'KMA'); title('Humidity vs KMA'); xlabel(start); ylabel('%');
subplot(2,2,3); plot(hm, ws1, 'b'); hold on; plot(hK, K.ws, 'ko');
grid on; legend('ours (vector mean)', 'KMA'); title('Wind speed vs KMA'); xlabel(start); ylabel('m/s');
subplot(2,2,4); plot(hm, wd1, 'b.'); hold on; plot(hK, K.wd, 'ko');
grid on; ylim([0 360]); yticks(0:90:360); legend('ours', 'KMA');
title('Wind direction (FROM) vs KMA'); xlabel(start); ylabel('\circ');
exportgraphics(f2, fullfile(out, 'S3_vs_KMA.png'), 'Resolution', 150);

%% ---------------- Local functions ----------------
function K = read_kma(f)
% Reads a KMA ASOS CSV (original download or converted). Columns are found by
% their units, so the Korean header encoding does not matter.
if isempty(f)
    dd = dir('OBS_ASOS*.csv');
    if ~isempty(dd), [~, i] = max([dd.datenum]); f = dd(i).name;
    elseif isfile('kma_asos_reference.csv'), f = 'kma_asos_reference.csv';
    else                                                  % not found -> let the user pick it
        [fn, fp] = uigetfile('*.csv', 'Select the KMA CSV file (OBS_ASOS_...csv)');
        if isequal(fn, 0), error('No KMA CSV selected.'); end
        f = fullfile(fp, fn);
    end
end
fid = fopen(f, 'r');
hdr = strtrim(strsplit(fgetl(fid), ','));
C = textscan(fid, repmat('%s', 1, numel(hdr)), 'Delimiter', ',', 'Whitespace', '');
fclose(fid);
C = [C{:}];                                               % rows x columns of text
H = lower(hdr);  isQC = contains(H, 'qc');
col = @(m) find(m & ~isQC);
num = @(j) fillmissing(str2double(C(:, j)), 'linear');

jt = find(~cellfun(@isempty, regexp(C(1,:), '^\d{4}[-/.]\d{1,2}[-/.]\d{1,2}', 'once')), 1);
tt = strrep(C(:, jt), '/', '-');
try,   K.time = datetime(tt, 'InputFormat', 'yyyy-MM-dd HH:mm', 'TimeZone', 'Asia/Seoul');
catch, K.time = datetime(tt, 'TimeZone', 'Asia/Seoul');  end

jT  = col(contains(H, 'c)') | contains(H, 'temp'));       % 기온(°C)
jRH = col(contains(H, '(%)') | contains(H, 'rh'));        % 습도(%)
jWS = col(contains(H, '(m/s)'));                          % 풍속(m/s)
jWD = col(contains(H, '(16') | contains(H, '(deg)'));     % 풍향(16방위) or 풍향(deg)
jP  = col(contains(H, 'hpa'));                            % ..., 현지기압(hPa), 해면기압(hPa)
if isempty(jT) || numel(jP) < 2
    error('The KMA file needs 기온 and 기압 (현지기압 + 해면기압) columns.');
end
K.temp  = num(jT(1));
K.p_sta = num(jP(end-1));  K.p_sea = num(jP(end));
K.synth = {};
if ~isempty(jRH), K.rh = num(jRH(1));
else, K.rh = 70 + 0*K.temp;  K.synth{end+1} = 'humidity';  end
if ~isempty(jWS) && ~isempty(jWD), K.ws = num(jWS(1));  K.wd = num(jWD(1));
else, K.ws = 4 + 0*K.temp;  K.wd = 250 + 0*K.temp;  K.synth{end+1} = 'wind';  end

[K.time, i] = sort(K.time);                               % make sure time goes forward
for fn = {'temp', 'p_sta', 'p_sea', 'rh', 'ws', 'wd'}, K.(fn{1}) = K.(fn{1})(i); end
K.file = f;
end

function d = delay63(t, y, t0, y0, y1)
% time after t0 for the response to cover 63.2 % of the step (interpolated)
r = (y - y0)/(y1 - y0);  lv = 1 - exp(-1);
i = find(t >= t0 & r >= lv, 1);
d = t(i-1) + (lv - r(i-1))/(r(i) - r(i-1))*(t(i) - t(i-1)) - t0;
end

function q = minute_flags(F)
% per minute: GOOD if >= 75 % of samples are GOOD, else the most common bad flag
q = repmat("GOOD", size(F,2), 1);
for m = 1:size(F,2)
    b = F(F(:,m) ~= "GOOD", m);
    if numel(b) > 0.25*size(F,1), q(m) = string(mode(categorical(b))); end
end
end