function result = run_S1_complete()
% RUN_S1_COMPLETE Complete Team S1 implementation for the five handbook scenarios.
% All input data are deterministic synthetic signals (rng(42)), not live sensor readings.
% Standalone: needs only base MATLAB (no +songdo package, no fixture files).
root=fileparts(fileparts(mfilename('fullpath'))); outDir=fullfile(root,'outputs');
if ~exist(outDir,'dir'), mkdir(outDir); end
result=struct('station','S1','station_id','STATION_CONVENSIA','synthetic_data',true,'scenario_results',struct());

%% S1-1: PIR first-order response and exact ZOH discretization
Fs=200; Ts=1/Fs; tau=.8; K=2.5; t=(0:Ts:5)'; x=ones(size(t));
a=exp(-Ts/tau); b=K*(1-a); y=zeros(size(t));
for k=2:numel(y), y(k)=a*y(k-1)+b*x(k-1); end
tr=t(find(y>=.9*K,1))-t(find(y>=.1*K,1));
f=figure('Name','S1-1 PIR Step Response','Visible','on'); plot(t,y,'LineWidth',1.4); hold on;
yline(.1*K,'--'); yline(.9*K,'--'); grid on; xlabel('Time (s)'); ylabel('Output (V)');
title('S1-1 PIR Step Response: ZOH at 200 Hz'); legend('PIR output','10% level','90% level','Location','southeast');
saveas(f,fullfile(outDir,'S1_1_pir_step_response.png'));
result.scenario_results.S1_1=struct('Fs_Hz',Fs,'Ts_s',Ts,'tau_s',tau,'K_V_per_person',K,'a',a,'b',b, ...
 'theoretical_rise_time_s',tau*log(9),'sampled_rise_time_s',tr,'settling_time_s',4*tau,'stable',abs(a)<1);

%% S1-2: 40 Hz anti-aliasing FIR and 12-bit mid-tread ADC
rng(42); Fs=200; FsHi=2000; tHi=(0:1/FsHi:4-1/FsHi)';
% A 130 Hz component is above the 100 Hz Nyquist limit of the 200 Hz ADC.
xHi=.75*sin(2*pi*5*tHi)+.25*sin(2*pi*130*tHi)+.025*randn(size(tHi));
bAA=local_windowed_fir(101,40,FsHi); xAAHi=filter(bAA,1,xHi);
idx=1:FsHi/Fs:numel(tHi); t2=tHi(idx); x2=xHi(idx); xAA=xAAHi(idx);
Vfs=3.3; bits=12; q=Vfs/2^bits; xADC=1.65+1.64*sin(2*pi*997*(0:19999)'/20000);
[xQ,~,e]=local_quantize(xADC,Vfs,bits);
f=figure('Name','S1-2 Anti-aliasing and ADC','Visible','on');
subplot(2,1,1); plot(t2,x2,'Color',[.65 .65 .65]); hold on; plot(t2,xAA,'LineWidth',1.2); xlim([0 .5]); grid on;
xlabel('Time (s)'); ylabel('Voltage (V)'); title('S1-2 40 Hz Causal Low-pass Demonstration'); legend('Input','Filtered');
subplot(2,1,2); histogram(e,41); grid on; xlabel('Quantization error (V)'); ylabel('Samples'); title('12-bit ADC Quantization Error');
saveas(f,fullfile(outDir,'S1_2_antialias_quantization.png'));
result.scenario_results.S1_2=struct('ADC_Fs_Hz',Fs,'pre_sampling_model_rate_Hz',FsHi,'cutoff_Hz',40,'fir_taps',numel(bAA),'VFS_V',Vfs,'bits',bits, ...
 'quantization_step_V',q,'theoretical_error_variance_V2',q^2/12,'measured_error_variance_V2',var(e,1), ...
 'theoretical_SQNR_dB',6.02*bits+1.76,'measured_SQNR_dB',10*log10(var(xADC,1)/max(var(e,1),eps)), ...
 'quantized_preview',xQ(1:20));

%% S1-3: signed entry/exit pulses, hysteresis, and 15-sample lockout
Fs=200; t3=(0:1/Fs:20-1/Fs)'; dv=.025*randn(size(t3));
pulseTimes=[1 2 3.5 5 6.2 8 9.5 11 13 14 16 18];
pulseSigns=[1 1 -1 1 -1 1 -1 -1 1 -1 1 -1];
for j=1:numel(pulseTimes)
 ix=round(pulseTimes(j)*Fs)+1; span=ix:min(ix+20,numel(dv));
 dv(span)=dv(span)+pulseSigns(j)*1.1*exp(-(0:numel(span)-1)'/5);
 if ix+5<=numel(dv), dv(ix+5)=dv(ix+5)+pulseSigns(j)*.28; end
end
gammaH=.75; gammaL=.20; lockout=15; state=false; lockRemain=0;
entries=zeros(size(dv)); exits=zeros(size(dv)); entryCount=0; exitCount=0; eventSamples=[];
for k=1:numel(dv)
 if lockRemain>0, lockRemain=lockRemain-1; end
 if ~state && lockRemain==0 && abs(dv(k))>=gammaH
  state=true; lockRemain=lockout; eventSamples(end+1,1)=k; %#ok<AGROW>
  if dv(k)>0, entryCount=entryCount+1; else, exitCount=exitCount+1; end
 elseif state && abs(dv(k))<=gammaL
  state=false;
 end
 entries(k)=entryCount; exits(k)=exitCount;
end
f=figure('Name','S1-3 Footstep Hysteresis','Visible','on');
subplot(2,1,1); plot(t3,dv); hold on; yline(gammaH,'--'); yline(-gammaH,'--'); yline(gammaL,':'); yline(-gammaL,':'); grid on;
xlabel('Time (s)'); ylabel('Differential voltage (V)'); title('S1-3 Signed Footstep Signal and Thresholds');
subplot(2,1,2); stairs(t3,entries); hold on; stairs(t3,exits); grid on; xlabel('Time (s)'); ylabel('Cumulative count');
legend('Entries','Exits','Location','northwest'); title('Entry and Exit Counts'); saveas(f,fullfile(outDir,'S1_3_footstep_hysteresis.png'));
result.scenario_results.S1_3=struct('high_threshold_V',gammaH,'low_threshold_V',gammaL,'lockout_samples',lockout, ...
 'lockout_ms',1000*lockout/Fs,'entry_count',entryCount,'exit_count',exitCount,'event_samples',eventSamples, ...
 'entry_count_series',entries,'exit_count_series',exits,'time_s',t3,'differential_voltage_V',dv);

%% S1-4: density and crowd surge estimation for 250 m^2 plaza
netCount=max(0,entries-exits); area=250; rho=netCount/area;
% Causal endpoint 5-point quadratic Savitzky-Golay smoothing coefficients.
sg5=[3 -5 -3 9 31]/35; rhoSmooth=filter(sg5,1,rho); drho=zeros(size(rhoSmooth));
dr=diff(rhoSmooth)./diff(t3); drho(2:end)=dr;
alarm=(rho>2.5)|(drho>.3);
f=figure('Name','S1-4 Crowd Density and Surge','Visible','on');
subplot(2,1,1); plot(t3,rho,'Color',[.7 .7 .7]); hold on; plot(t3,rhoSmooth,'LineWidth',1.2); yline(2.5,'r--'); grid on;
xlabel('Time (s)'); ylabel('People / m^2'); legend('Density','Smoothed density','Alarm threshold'); title('S1-4 Plaza Density');
subplot(2,1,2); plot(t3,drho); hold on; yline(.3,'r--'); stairs(t3,double(alarm)*max(.35,max(drho))); grid on;
xlabel('Time (s)'); ylabel('People / m^2 / s'); legend('Density rate','Rate threshold','Alarm active'); title('Crowd Surge Alarm');
saveas(f,fullfile(outDir,'S1_4_crowd_density_surge.png'));
result.scenario_results.S1_4=struct('plaza_area_m2',area,'net_count',netCount,'density_people_m2',rho, ...
 'smoothed_density_people_m2',rhoSmooth,'density_rate_people_m2_s',drho,'surge_alarm',alarm, ...
 'density_threshold_people_m2',2.5,'rate_threshold_people_m2_s',.3,'alarm_sample_count',sum(alarm));

%% S1-5: Sensor Grid JSON and CSV export
nrec=100; idx=(161:160+nrec)';   % 0.8-1.3 s: includes the first entry pulse
generatedAt=datetime('now','TimeZone','UTC'); generatedAt.Format="yyyy-MM-dd'T'HH:mm:ss.SSS'Z'";
recordTimes=generatedAt+seconds(t3(idx(:))-t3(idx(1))); recordTimes.Format="yyyy-MM-dd'T'HH:mm:ss.SSS'Z'";
timestamp=cellstr(string(recordTimes(:))); quality=repmat({'GOOD'},nrec,1);
records=struct('timestamp',timestamp,'channel',repmat({'PED_PIR_COUNT'},nrec,1), ...
 'raw_value',num2cell(netCount(idx(:))),'filtered_value',num2cell(rhoSmooth(idx(:))), ...
 'unit',repmat({'people'},nrec,1),'quality_flag',quality);
packet=struct('schema_version','1.0','generated_at',char(generatedAt),'station_id','STATION_CONVENSIA', ...
 'latitude',37.3888,'longitude',126.6534,'records',records,'synthetic_data',true);
jsonFile=fullfile(outDir,'S1_telemetry.json'); fid=fopen(jsonFile,'w');
assert(fid>=0,'Could not create telemetry JSON file.'); fwrite(fid,jsonencode(packet),'char'); fclose(fid);
csvFile=fullfile(outDir,'S1_telemetry.csv'); writetable(struct2table(records),csvFile);
result.scenario_results.S1_5=struct('json_file',jsonFile,'csv_file',csvFile,'record_count',nrec, ...
 'station_id','STATION_CONVENSIA','latitude',37.3888,'longitude',126.6534,'schema_version','1.0', ...
 'payload',packet,'note','All data are deterministic synthetic demonstration data.');
f=figure('Name','S1-5 Sensor Grid Export','Visible','on');
tx=t3(idx(end));
subplot(2,1,1); plot(t3,netCount,'Color',[.6 .6 .6],'LineWidth',1.2); hold on; plot(t3(idx(:)),netCount(idx(:)),'b','LineWidth',2.2);
xline(t3(idx(1)),'g--'); xline(tx,'r--'); grid on; ylabel('Net count (people)'); legend('Full run','Exported records','Export start','Export end','Location','northwest'); title('S1-5 Exported records (100 samples, 0.8-1.3 s) inside the full run');
subplot(2,1,2); plot(t3,rhoSmooth,'Color',[.6 .6 .6],'LineWidth',1.2); hold on; plot(t3(idx(:)),rhoSmooth(idx(:)),'b','LineWidth',2.2);
xline(tx,'r--'); grid on; xlabel('Time (s)'); ylabel('Density (people/m^2)'); title(sprintf('Exported filtered value: %d records, all flagged GOOD, JSON + CSV written',nrec));
saveas(f,fullfile(outDir,'S1_5_sensor_grid_export.png'));
save(fullfile(outDir,'S1_results.mat'),'result');
fprintf('S1 complete: five scenarios run. Outputs are in %s\n',outDir);
end

function b = local_windowed_fir(N, fc, Fs)
% Causal windowed-sinc low-pass: N odd taps, Hann window, DC gain 1, symmetric (linear phase).
M = (N-1)/2;  n = (0:N-1) - M;  wc = 2*pi*fc/Fs;  x = wc*n/pi;
s = ones(size(x));  nz = x ~= 0;  s(nz) = sin(pi*x(nz))./(pi*x(nz));
b = (wc/pi)*s .* (0.5 - 0.5*cos(2*pi*(0:N-1)/(N-1)));
b = b/sum(b);
end

function [xq, code, e] = local_quantize(x, Vfs, bits)
% Mid-tread uniform quantizer on [0, Vfs): xq = q*round(x/q), error e = xq - x.
q = Vfs/2^bits;
code = min(max(round(x/q), 0), 2^bits - 1);
xq = code*q;
e = xq - x;
end
