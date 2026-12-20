function T = songdo_tasks()
% SONGDO_TASKS  Catalog of the 5 stations x 5 scenarios = 25 tasks of the handbook (sec. 4).
%   T = songdo_tasks();   % struct array: team, code, title, runner, summary
% Used by SongdoLauncher (task / subtask menu) and by the tests.
rows = {
 'S1','S1-1','PIR step response and exact ZOH discretization','Tr = 1.76 s, Ts = 3.2 s, a = 0.99377, b = 0.01557';
 'S1','S1-2','Anti-aliasing (40 Hz) and 12-bit ADC quantization noise','SQNR 74.0 dB, var(e) = q^2/12';
 'S1','S1-3','Entry/exit state machine with Schmitt hysteresis','no false counts, 15-sample lockout';
 'S1','S1-4','Plaza density and crowd-surge alarm (250 m^2)','Savitzky-Golay rate, 2.5 p/m^2 alarm';
 'S1','S1-5','Sensor Grid JSON/CSV export and ingestion','PED_PIR_COUNT, schema 1.0';
 'S2','S2-1','60 Hz notch, anti-alias FIR and 48 to 8 kHz decimation','18 kHz tone must not fold back';
 'S2','S2-2','IEC 61672 A-weighting filter (bilinear, IIR biquads)','+1.2 dB at 1 kHz, -26.2 dB at 100 Hz';
 'S2','S2-3','Rolling Leq and STFT features','Nw = 512, Hann, 50 % overlap';
 'S2','S2-4','Siren detection (650/950 Hz) with hysteresis','EVENT_SIREN_FLAG, no bus-rumble triggers';
 'S2','S2-5','Telemetry export and NoiseLab benchmark','SPL_DBA_100MS, LEQ_1S_DBA, Lden';
 'S3','S3-1','PT100 thermal lag compensation','65 % less tracking delay after a 5 degC drop';
 'S3','S3-2','Wind vector averaging and gust detection','10 s vector mean, 3 s moving max';
 'S3','S3-3','Humidity median filter and quality flags','5-point causal median, 2 %/s limit';
 'S3','S3-4','Hypsometric reduction to sea-level pressure','compare with KMA ASOS 512';
 'S3','S3-5','1-minute telemetry and KMA ASOS cross-check','real KMA data, zero schema violations';
 'S4','S4-1','Laser particle counter conditioning, 16-bit ADC, FIR','25 Hz analog AA, N = 45, fc = 5 Hz';
 'S4','S4-2','NDIR CO2 ZOH model and 24 h baseline auto-zero','tau = 30 s, Ts = 1 s';
 'S4','S4-3','VOC 60 Hz notch and Kalman smoothing','r = 0.96 notch, steady-state Kalman';
 'S4','S4-4','Korean CAI index categories for PM2.5','Good/Moderate/Unhealthy/Very Unhealthy';
 'S4','S4-5','Telemetry export and AirKorea alignment','PM25, PM10, CO2, AQI_CAI_LEVEL';
 'S5','S5-1','Hydrostatic water level and wave rejection','N = 61, fc = 0.05 Hz at Fs = 1 Hz';
 'S5','S5-2','Turbidity pulse tracking (peak-preserving filter)','NTU, bio-film drift removed';
 'S5','S5-3','Salinity from conductivity and temperature','+2.1 %/degC compensation';
 'S5','S5-4','M2 tidal harmonic versus sluice flushing','T = 12.42 h by DFT';
 'S5','S5-5','Telemetry export and MEIS alignment','TURBIDITY_NTU < 15, SALINITY_PSU 26 to 32' };
runners = struct('S1', 'run_S1_complete', 'S2', 'run_S2', 'S3', 'run_S3', 'S4', 'run_S4', 'S5', 'run_S5');
T = struct('team', {}, 'code', {}, 'title', {}, 'runner', {}, 'summary', {});
for i = 1:size(rows, 1)
    T(end+1) = struct('team', rows{i,1}, 'code', rows{i,2}, 'title', rows{i,3}, ...
        'runner', runners.(rows{i,1}), 'summary', rows{i,4}); %#ok<AGROW>
end
end
