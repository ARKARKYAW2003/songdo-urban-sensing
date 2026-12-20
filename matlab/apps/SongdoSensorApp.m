classdef SongdoSensorApp < handle
% SONGDOSENSORAPP  Songdo Urban Sensing - engineering instrument (programmatic App Designer style).
%   app = SongdoSensorApp;      % opens the window
%
% Dual-trace oscilloscope (raw vs causal-filtered), one-sided amplitude spectrum (Hann window with
% coherent-gain correction), live telemetry table and Sensor Grid JSON/CSV export.
% Real-time engine: timer (fixedSpacing), causal windowed-sinc FIR with the filter state vector kept
% between blocks (no filtfilt), FIFO ring buffers, spectrum refreshed every 4th block.
% Modes: 1 simulation, 2 replay of ../../telemetry/S*_telemetry.json, 3 serial hardware (one number per line).
% Base MATLAB only (R2023b or later). No course package needed.

    properties (Access = public)
        UIFigure
        StationDD
        ModeDD
        ChannelDD
        FsEdit
        FcEdit
        StartBtn
        StopBtn
        ExportBtn
        StatusLbl
        AxTime
        AxFreq
        Tbl
    end

    properties (Access = private)
        Reg                 % station / channel registry
        Timer               % MATLAB timer object
        Ser = []            % serialport object (mode 3)
        b = 1               % FIR coefficients
        zi = []             % filter state vector, kept between blocks
        Fs = 200
        Fc = 15
        L = 10              % block size (samples)
        TapN = 51
        RawBuf
        FiltBuf
        NDisp = 800
        BlockCount = 0
        tSim = 0
        Running = false
        LogRows = cell(0, 6)
        ReplayData = []
        ReplayPos = 1
        PrevRaw = NaN
        LastFlag = 'GOOD'
        HLRaw
        HLFilt
        HLSpec
    end

    methods (Access = public)
        function app = SongdoSensorApp(stationIdx)
            % app = SongdoSensorApp;       opens on station S1
            % app = SongdoSensorApp(3);    opens on station S3 (used by SongdoLauncher)
            app.Reg = SongdoSensorApp.registry();
            app.buildUI();
            if nargin > 0 && stationIdx >= 1 && stationIdx <= numel(app.Reg), app.StationDD.Value = stationIdx; end
            app.onStationChanged();
        end

        function delete(app)
            app.shutdownTimer();
            if ~isempty(app.UIFigure) && isvalid(app.UIFigure), delete(app.UIFigure); end
        end
    end

    % ------------------------------------------------------------------ UI
    methods (Access = private)
        function buildUI(app)
            app.UIFigure = uifigure('Name', 'Songdo Urban Sensing - Engineering Instrument', ...
                'Position', [60 60 1200 720], 'CloseRequestFcn', @(~,~) app.delete());
            mainGrid = uigridlayout(app.UIFigure, [1 2]);
            mainGrid.ColumnWidth = {270, '1x'};

            gl = uigridlayout(mainGrid, [15 1]);                    % left control panel
            gl.RowHeight = [repmat({24}, 1, 10), {34, 34, 34, 34, 90}];
            gl.Padding = [10 10 10 10];
            uilabel(gl, 'Text', 'Station', 'FontWeight', 'bold');
            ids = arrayfun(@(s) sprintf('%s  %s', s.team, s.name), app.Reg, 'UniformOutput', false);
            app.StationDD = uidropdown(gl, 'Items', ids, 'ItemsData', 1:numel(app.Reg), 'Value', 1, ...
                'ValueChangedFcn', @(~,~) app.onStationChanged());
            uilabel(gl, 'Text', 'Operating mode', 'FontWeight', 'bold');
            app.ModeDD = uidropdown(gl, 'Items', {'1: Simulation', '2: Replay telemetry', '3: Hardware (serial)'}, ...
                'ItemsData', [1 2 3], 'Value', 1, 'ValueChangedFcn', @(~,~) app.onModeChanged());
            uilabel(gl, 'Text', 'Sensor channel', 'FontWeight', 'bold');
            app.ChannelDD = uidropdown(gl, 'Items', {'-'}, 'ValueChangedFcn', @(~,~) app.onChannelChanged());
            uilabel(gl, 'Text', 'Sampling rate Fs (Hz)', 'FontWeight', 'bold');
            app.FsEdit = uieditfield(gl, 'numeric', 'Value', 200, 'Limits', [0.1 20000], 'ValueChangedFcn', @(~,~) app.onParam());
            uilabel(gl, 'Text', 'FIR cutoff fc (Hz)', 'FontWeight', 'bold');
            app.FcEdit = uieditfield(gl, 'numeric', 'Value', 15, 'Limits', [0.001 10000], 'ValueChangedFcn', @(~,~) app.onParam());
            app.StartBtn  = uibutton(gl, 'push', 'Text', 'START STREAM', 'ButtonPushedFcn', @(~,~) app.startStream(), ...
                'BackgroundColor', [0.75 0.95 0.75]);
            app.StopBtn   = uibutton(gl, 'push', 'Text', 'STOP', 'ButtonPushedFcn', @(~,~) app.stopStream(), ...
                'Enable', 'off', 'BackgroundColor', [0.97 0.8 0.8]);
            app.ExportBtn = uibutton(gl, 'push', 'Text', 'EXPORT SENSOR GRID JSON', 'ButtonPushedFcn', @(~,~) app.exportJSON());
            uibutton(gl, 'push', 'Text', 'TASK LAUNCHER (run S1-S5 scenarios)', 'ButtonPushedFcn', @(~,~) SongdoLauncher());
            app.StatusLbl = uilabel(gl, 'Text', 'Stopped', 'VerticalAlignment', 'top', 'WordWrap', 'on');

            gr = uigridlayout(mainGrid, [3 1]);                     % right display area
            gr.RowHeight = {'1x', '1x', 170};
            app.AxTime = uiaxes(gr);   grid(app.AxTime, 'on');
            title(app.AxTime, 'Dual-trace oscilloscope (gray: raw, blue: causal FIR)');
            xlabel(app.AxTime, 'Time (s)');  ylabel(app.AxTime, 'Value');
            app.HLRaw  = plot(app.AxTime, nan, nan, 'Color', [0.65 0.65 0.65]);   hold(app.AxTime, 'on');
            app.HLFilt = plot(app.AxTime, nan, nan, 'b', 'LineWidth', 1.4);       hold(app.AxTime, 'off');
            legend(app.AxTime, {'Raw', 'Filtered'}, 'Location', 'northwest');

            app.AxFreq = uiaxes(gr);   grid(app.AxFreq, 'on');
            title(app.AxFreq, 'One-sided amplitude spectrum (Hann window, coherent-gain corrected)');
            xlabel(app.AxFreq, 'Frequency (Hz)');  ylabel(app.AxFreq, 'Amplitude');
            app.HLSpec = plot(app.AxFreq, nan, nan, 'r');

            app.Tbl = uitable(gr, 'Data', cell(0, 6), ...
                'ColumnName', {'Timestamp (UTC)', 'Station', 'Channel', 'Raw', 'Filtered', 'Quality'});
        end

        function s = station(app), s = app.Reg(app.StationDD.Value); end
        function c = channel(app), c = app.station().ch(app.ChannelDD.Value); end

        function onStationChanged(app)
            app.stopStream();
            s = app.station();
            app.ChannelDD.Items = {s.ch.name};
            app.ChannelDD.ItemsData = 1:numel(s.ch);
            app.ChannelDD.Value = 1;
            app.onChannelChanged();
        end

        function onChannelChanged(app)
            app.stopStream();
            c = app.channel();
            app.FsEdit.Value = c.Fs;  app.FcEdit.Value = c.fc;
            app.configure(true);
        end

        function onModeChanged(app)
            app.stopStream();
            app.configure(true);
        end

        function onParam(app)
            % live tuning: Fs change resets the buffers; fc change only redesigns the filter and re-primes the state
            wasRunning = app.Running;
            if wasRunning, app.stopTimerOnly(); end
            app.configure(app.FsEdit.Value ~= app.Fs);
            if wasRunning, app.startTimer(); end
        end

        function configure(app, resetBuffers)
            app.Fs = app.FsEdit.Value;
            app.Fc = min(app.FcEdit.Value, 0.45*app.Fs);
            if app.Fc ~= app.FcEdit.Value, app.FcEdit.Value = app.Fc; end
            app.b = SongdoSensorApp.windowedSinc(app.TapN, app.Fc, app.Fs);
            app.L = max(1, round(app.Fs*0.05));
            app.NDisp = min(4000, max(100, round(4*app.Fs)));
            app.NDisp = max(app.NDisp, 4*app.L);
            if resetBuffers || numel(app.RawBuf) ~= app.NDisp
                app.RawBuf = nan(app.NDisp, 1);  app.FiltBuf = nan(app.NDisp, 1);
                app.BlockCount = 0;  app.tSim = 0;  app.PrevRaw = NaN;  app.LogRows = cell(0, 6);
                app.Tbl.Data = app.LogRows;
            end
            app.zi = [];                                         % re-primed on the next block (no start-up transient)
            tAxis = ((-app.NDisp+1):0)'/app.Fs;
            app.HLRaw.XData = tAxis;  app.HLFilt.XData = tAxis;
            app.HLRaw.YData = app.RawBuf;  app.HLFilt.YData = app.FiltBuf;
            xlim(app.AxTime, [tAxis(1) 0]);
            xlim(app.AxFreq, [0 app.Fs/2]);
            title(app.AxFreq, sprintf('One-sided amplitude spectrum (Nyquist Fs/2 = %.4g Hz)', app.Fs/2));
            ylabel(app.AxTime, app.channel().unit);
            app.loadReplay();
            app.setStatus('Stopped');
        end

        function loadReplay(app)
            app.ReplayData = [];  app.ReplayPos = 1;
            if app.ModeDD.Value ~= 2, return; end
            root = fileparts(fileparts(fileparts(mfilename('fullpath'))));
            f = fullfile(root, 'telemetry', sprintf('%s_telemetry.json', app.station().team));
            if ~isfile(f), return; end
            try
                d = jsondecode(fileread(f));  R = d.records;  if iscell(R), R = [R{:}]; end
                sel = strcmp({R.channel}, app.channel().name);
                app.ReplayData = double([R(sel).raw_value]');
            catch
                app.ReplayData = [];
            end
        end

        function setStatus(app, extra)
            tShown = app.BlockCount*app.L/app.Fs;
            app.StatusLbl.Text = sprintf('%s\nTime: %.1f s | Blocks: %d | Quality: %s\nBlock L = %d samples, tick %.0f ms, %d-tap FIR', ...
                extra, tShown, app.BlockCount, app.LastFlag, app.L, 1000*app.L/app.Fs, app.TapN);
        end
    end

    % ---------------------------------------------------------- streaming
    methods (Access = private)
        function startStream(app)
            if app.Running, return; end
            if app.ModeDD.Value == 3 && ~app.openSerial()
                app.ModeDD.Value = 1;  app.configure(true);
            end
            if app.ModeDD.Value == 2 && isempty(app.ReplayData)
                uialert(app.UIFigure, 'No replay data for this channel in ../telemetry. Using simulation.', 'Replay');
                app.ModeDD.Value = 1;  app.configure(true);
            end
            app.zi = [];
            app.startTimer();
        end

        function startTimer(app)
            app.shutdownTimer();
            period = max(0.001, round(1000*app.L/app.Fs)/1000);
            app.Timer = timer('ExecutionMode', 'fixedSpacing', 'Period', period, 'BusyMode', 'drop', ...
                'TimerFcn', @(~,~) app.onTick(), 'ErrorFcn', @(~,~) app.stopStream());
            app.Running = true;
            app.StartBtn.Enable = 'off';  app.StopBtn.Enable = 'on';
            start(app.Timer);
        end

        function stopStream(app)
            app.stopTimerOnly();
            app.Running = false;
            if ~isempty(app.UIFigure) && isvalid(app.UIFigure)
                app.StartBtn.Enable = 'on';  app.StopBtn.Enable = 'off';
                app.setStatus('Stopped');
            end
        end

        function stopTimerOnly(app)
            if ~isempty(app.Timer) && isvalid(app.Timer)
                stop(app.Timer);  delete(app.Timer);
            end
            app.Timer = [];
        end

        function shutdownTimer(app)
            app.stopTimerOnly();
            if ~isempty(app.Ser), try, delete(app.Ser); catch, end, end
            app.Ser = [];
        end

        function ok = openSerial(app)
            ok = false;
            try
                ports = serialportlist("available");
                if isempty(ports)
                    uialert(app.UIFigure, 'No free serial port found. Switching to simulation.', 'Hardware');
                    return;
                end
                app.Ser = serialport(ports(1), 115200, 'Timeout', 1);
                configureTerminator(app.Ser, "LF");
                ok = true;
            catch ME
                uialert(app.UIFigure, ['Serial port error: ' ME.message], 'Hardware');
            end
        end

        function x = acquire(app)
            n = app.L;  c = app.channel();
            switch app.ModeDD.Value
                case 2
                    idx = mod(app.ReplayPos - 1 + (0:n-1)', numel(app.ReplayData)) + 1;
                    x = app.ReplayData(idx);
                    app.ReplayPos = mod(app.ReplayPos - 1 + n, numel(app.ReplayData)) + 1;
                case 3
                    x = nan(n, 1);
                    for k = 1:n
                        try, x(k) = str2double(readline(app.Ser)); catch, end
                    end
                otherwise
                    t = app.tSim + (0:n-1)'/app.Fs;
                    fsig = 0.1*app.Fc;  fint = min(0.45*app.Fs, 3*app.Fc);
                    x = c.base + c.amp*sin(2*pi*fsig*t) + 0.5*c.amp*sin(2*pi*fint*t) + 0.05*c.amp*randn(n, 1);
                    app.tSim = app.tSim + n/app.Fs;
            end
        end

        function onTick(app)
            if ~app.Running || isempty(app.UIFigure) || ~isvalid(app.UIFigure), return; end
            x = app.acquire();
            if isempty(app.zi), app.zi = SongdoSensorApp.primeState(app.b, x(1)); end
            [y, app.zi] = filter(app.b, 1, x, app.zi);            % causal, state carried to the next block
            n = numel(x);
            app.RawBuf  = [app.RawBuf(n+1:end);  x];
            app.FiltBuf = [app.FiltBuf(n+1:end); y];
            app.HLRaw.YData = app.RawBuf;  app.HLFilt.YData = app.FiltBuf;
            app.LastFlag = SongdoSensorApp.qualityFlag(x(end), app.PrevRaw, app.channel());
            app.PrevRaw = x(end);
            if mod(app.BlockCount, 4) == 0
                m = min(1024, app.NDisp);  seg = app.FiltBuf(end-m+1:end);
                if ~any(isnan(seg))
                    [f, P] = SongdoSensorApp.spectrum(seg, app.Fs);
                    app.HLSpec.XData = f;  app.HLSpec.YData = P;
                end
                ts = char(datetime('now', 'TimeZone', 'UTC', 'Format', 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z'''));
                row = {ts, app.station().id, app.channel().name, sprintf('%.3f', x(end)), sprintf('%.3f', y(end)), app.LastFlag};
                app.LogRows = [row; app.LogRows];
                if size(app.LogRows, 1) > 12, app.LogRows = app.LogRows(1:12, :); end
                app.Tbl.Data = app.LogRows;
            end
            app.BlockCount = app.BlockCount + 1;
            app.setStatus('Streaming');
            drawnow limitrate;
        end
    end

    % ------------------------------------------------------------ export
    methods (Access = private)
        function exportJSON(app)
            ok = ~isnan(app.RawBuf);
            if nnz(ok) < 2
                uialert(app.UIFigure, 'Start the stream first so there is data to export.', 'Export');
                return;
            end
            n = min(100, nnz(ok));
            raw = app.RawBuf(end-n+1:end);  filt = app.FiltBuf(end-n+1:end);
            c = app.channel();  s = app.station();
            tEnd = datetime('now', 'TimeZone', 'UTC');
            tt = tEnd - seconds((n-1:-1:0)'/app.Fs);  tt.Format = 'yyyy-MM-dd''T''HH:mm:ss.SSS''Z''';
            stamps = cellstr(string(tt));
            flags = repmat({'GOOD'}, n, 1);
            for k = 1:n
                if k == 1, prev = NaN; else, prev = raw(k-1); end
                flags{k} = SongdoSensorApp.qualityFlag(raw(k), prev, c);
            end
            rec = struct('timestamp', stamps, 'channel', c.name, 'raw_value', num2cell(round(raw*1000)/1000), ...
                'filtered_value', num2cell(round(filt*1000)/1000), 'unit', c.unit, 'quality_flag', flags);
            tEnd.Format = 'yyyy-MM-dd''T''HH:mm:ss''Z''';
            pkt = struct('schema_version', '1.0', 'generated_at', char(tEnd), 'station_id', s.id, ...
                'latitude', s.lat, 'longitude', s.lon, 'records', rec);
            if app.ModeDD.Value == 1, pkt.synthetic_data = true; end
            outDir = fullfile(fileparts(fileparts(fileparts(mfilename('fullpath')))), 'outputs');
            if ~exist(outDir, 'dir'), mkdir(outDir); end
            base = fullfile(outDir, sprintf('SongdoApp_%s', c.name));
            fid = fopen([base '.json'], 'w');  fprintf(fid, '%s', jsonencode(pkt, 'PrettyPrint', true));  fclose(fid);
            writetable(struct2table(rec), [base '.csv']);
            uialert(app.UIFigure, sprintf('%d records written to:\n%s.json / .csv', n, base), 'Export done', 'Icon', 'success');
        end
    end

    % ----------------------------------------------------------- helpers
    methods (Static)
        function b = windowedSinc(N, fc, Fs)
            % causal windowed-sinc low-pass, Hann window, DC gain 1, symmetric (linear phase, delay (N-1)/2 samples)
            M = (N-1)/2;  n = (0:N-1) - M;  wc = 2*pi*fc/Fs;  x = wc*n/pi;
            s = ones(size(x));  nz = x ~= 0;  s(nz) = sin(pi*x(nz))./(pi*x(nz));
            b = (wc/pi)*s .* (0.5 - 0.5*cos(2*pi*(0:N-1)/(N-1)));
            b = b/sum(b);
        end

        function zi = primeState(b, x0)
            % FIR filter state for a constant input x0 (removes the start-up transient)
            c = cumsum(b(end:-1:2));
            zi = x0*fliplr(c);
            zi = zi(:);
        end

        function [f, P] = spectrum(x, Fs)
            x = x(:);  N = numel(x);
            w = 0.5 - 0.5*cos(2*pi*(0:N-1)'/N);
            X = fft(x.*w);
            P = abs(X(1:floor(N/2)+1))/(N*mean(w));
            P(2:end-1) = 2*P(2:end-1);
            f = (0:floor(N/2))'*Fs/N;
        end

        function q = qualityFlag(x, prev, c)
            % handbook eq. 15
            if isnan(x), q = 'DROPOUT';
            elseif x < c.xmin || x > c.xmax, q = 'OUT_OF_RANGE';
            elseif ~isnan(prev) && abs(x - prev) > c.jump, q = 'SUSPECT_JUMP';
            else, q = 'GOOD';
            end
        end

        function R = registry()
            % channel fields: name, unit, Fs, fc, base, amp (simulation), xmin, xmax, jump (max step per sample)
            mk = @(n,u,fs,fc,base,amp,lo,hi) struct('name',n,'unit',u,'Fs',fs,'fc',fc,'base',base,'amp',amp,'xmin',lo,'xmax',hi,'jump',2*amp);
            R = struct('team', {}, 'name', {}, 'id', {}, 'lat', {}, 'lon', {}, 'ch', {});
            R(1) = struct('team','S1','name','Convensia','id','STATION_CONVENSIA','lat',37.3888,'lon',126.6534, ...
                'ch',[mk('PED_PIR_COUNT','people',200,15,10,4,0,500); mk('PED_PRESSURE_RAW','V',200,20,1.5,0.5,0,3.3)]);
            R(2) = struct('team','S2','name','Technopark acoustic','id','STATION_TECHNOPARK_ACOUSTIC','lat',37.3820,'lon',126.6560, ...
                'ch',[mk('MIC_RAW_VOLTS','V',2000,300,1.65,0.4,0,3.3); mk('SPL_DBA_100MS','dBA',10,2,66,6,20,140)]);
            R(3) = struct('team','S3','name','Central Park weather','id','STATION_CENTRAL_PARK_WEATHER','lat',37.3930,'lon',126.6345, ...
                'ch',[mk('AIR_TEMP_C','degC',10,0.5,12,3,-40,60); mk('WIND_SPEED_MPS','m/s',10,1,4,2,0,75)]);
            R(4) = struct('team','S4','name','Techno-Park air quality','id','STATION_TECHNOPARK_AIRQUALITY','lat',37.3812,'lon',126.6620, ...
                'ch',[mk('PM25_UG_M3','ug/m3',100,5,25,10,0,1000); mk('CO2_NDIR_PPM','ppm',1,0.1,450,60,300,5000)]);
            R(5) = struct('team','S5','name','Waterfront hydrology','id','STATION_WATERFRONT_CANAL','lat',37.3980,'lon',126.6210, ...
                'ch',[mk('WATER_LEVEL_M','m',1,0.05,2.1,0.8,0,10); mk('TURBIDITY_NTU','NTU',1,0.1,5,3,0,1000)]);
        end
    end
end
