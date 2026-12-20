function SongdoLauncher()
% SONGDOLAUNCHER  Integrated task launcher for the Songdo Sensor Grid (final-term user interface).
%   >> SongdoLauncher
% Choose WHICH TASK (station S1..S5 or all five) and WHICH SUBTASK (x-1 ... x-5 or all) to run, then press
% RUN. From the same window you can open the engineering instrument (SongdoSensorApp) on the chosen
% station, run the 10 preflight tests, merge and validate the telemetry, and post it to the mock receiver.
% Base MATLAB (R2023b or later), no toolboxes. Figures open docked in the normal Figures window.
% Note: a station runner computes all five of its scenarios (the telemetry export depends on them);
% choosing one subtask keeps only that subtask's figure open and brings it to the front.

here = fileparts(mfilename('fullpath'));
addpath(here, fullfile(here, 'apps'), fullfile(here, 'tests'));
T = songdo_tasks();  Reg = songdo_registry();
teams = {'S1', 'S2', 'S3', 'S4', 'S5'};
teamNames = {'S1  Pedestrian flow (Convensia)', 'S2  Traffic acoustics (Technopark)', 'S3  Micro-weather (Central Park)', ...
             'S4  Air quality (Techno-Park)', 'S5  Waterfront hydrology (Aam Lake)', 'ALL  All five stations + merge'};
status = repmat({'ready'}, numel(T), 1);
inst = [];                                                   % keeps the instrument handle alive

fig = uifigure('Name', 'Songdo Sensor Grid - Task Launcher', 'Position', [80 60 1180 700]);
mg = uigridlayout(fig, [1 2]);  mg.ColumnWidth = {330, '1x'};

lp = uigridlayout(mg, [15 1]);  lp.Padding = [12 12 12 12];
lp.RowHeight = {30, 18, 26, 18, 26, 62, 8, 36, 36, 36, 36, 36, 36, '1x', 20};
uilabel(lp, 'Text', 'Songdo Sensor Grid', 'FontSize', 20, 'FontWeight', 'bold');
uilabel(lp, 'Text', '1. Task (station)', 'FontWeight', 'bold');
ddTask = uidropdown(lp, 'Items', teamNames, 'ItemsData', 1:6, 'Value', 1, 'ValueChangedFcn', @(~,~) onTask());
uilabel(lp, 'Text', '2. Subtask', 'FontWeight', 'bold');
ddSub = uidropdown(lp, 'Items', {'-'}, 'ItemsData', 0, 'ValueChangedFcn', @(~,~) onSub());
lblInfo = uilabel(lp, 'Text', '', 'WordWrap', 'on', 'VerticalAlignment', 'top');
uilabel(lp, 'Text', '');
btnRun = uibutton(lp, 'push', 'Text', 'RUN SELECTED TASK', 'FontWeight', 'bold', 'BackgroundColor', [0.75 0.95 0.75], ...
    'ButtonPushedFcn', @(~,~) runSelected());
uibutton(lp, 'push', 'Text', 'OPEN ENGINEERING INSTRUMENT', 'ButtonPushedFcn', @(~,~) openInstrument());
uibutton(lp, 'push', 'Text', 'RUN 10 PREFLIGHT TESTS', 'ButtonPushedFcn', @(~,~) runTests());
uibutton(lp, 'push', 'Text', 'MERGE + VALIDATE TELEMETRY', 'ButtonPushedFcn', @(~,~) runMerge());
uibutton(lp, 'push', 'Text', 'POST TO MOCK RECEIVER', 'ButtonPushedFcn', @(~,~) postReceiver());
uibutton(lp, 'push', 'Text', 'START MOCK RECEIVER (Python)', 'ButtonPushedFcn', @(~,~) startReceiver());
lblState = uilabel(lp, 'Text', 'Ready.', 'WordWrap', 'on', 'VerticalAlignment', 'top');
uilabel(lp, 'Text', 'Inha University - Signal and System Design', 'FontColor', [0.4 0.4 0.4]);

rp = uigridlayout(mg, [2 1]);  rp.RowHeight = {'1x', '1x'};
tbl = uitable(rp, 'ColumnName', {'Task', 'Title', 'Key result', 'Status'}, 'ColumnWidth', {50, 330, 'auto', 70}, ...
    'RowStriping', 'on', 'CellSelectionCallback', @(~, ev) onCell(ev));
logArea = uitextarea(rp, 'Editable', 'off', 'FontName', 'Courier New', 'Value', {'Songdo task launcher ready.'});
refreshTable();  onTask();

    % ----------------------------------------------------------- selection
    function onTask()
        k = ddTask.Value;
        if k == 6
            ddSub.Items = {'All 25 subtasks'};  ddSub.ItemsData = 0;  ddSub.Value = 0;
        else
            idx = find(strcmp({T.team}, teams{k}));
            ddSub.Items = [{sprintf('All subtasks (%s-1 to %s-5)', teams{k}, teams{k})}, ...
                           arrayfun(@(i) sprintf('%s  %s', T(i).code, T(i).title), idx, 'UniformOutput', false)];
            ddSub.ItemsData = [0, 1:numel(idx)];  ddSub.Value = 0;
        end
        onSub();
    end

    function onSub()
        k = ddTask.Value;  s = ddSub.Value;
        if k == 6
            lblInfo.Text = 'Runs run_all_scenarios (S1 to S5, 25 scenarios) and merges all telemetry into ../telemetry.';
        elseif s == 0
            st = Reg(k);
            lblInfo.Text = sprintf('%s  (%.4f N, %.4f E). Runs all five scenarios of this station and writes its telemetry.', st.id, st.lat, st.lon);
        else
            t = taskOf(k, s);
            lblInfo.Text = sprintf('%s: %s. Key result: %s.', t.code, t.title, t.summary);
        end
    end

    function onCell(ev)
        if isempty(ev.Indices), return; end
        r = ev.Indices(1);  k = find(strcmp(teams, T(r).team));
        ddTask.Value = k;  onTask();
        ddSub.Value = r - find(strcmp({T.team}, T(r).team), 1) + 1;  onSub();
    end

    function t = taskOf(k, s)
        idx = find(strcmp({T.team}, teams{k}));
        t = T(idx(s));
    end

    function refreshTable()
        d = cell(numel(T), 4);
        for i = 1:numel(T), d(i,:) = {T(i).code, T(i).title, T(i).summary, status{i}}; end
        tbl.Data = d;
    end

    % -------------------------------------------------------------- actions
    function runSelected()
        k = ddTask.Value;  s = ddSub.Value;
        btnRun.Enable = 'off';  cleanup = onCleanup(@() set(btnRun, 'Enable', 'on'));
        if k == 6
            status(:) = {'running'};  refreshTable();  note('Running run_all_scenarios ...');
            try
                out = evalc('run_all_scenarios()');
                status(:) = {'done'};  addLog(out);  note('All five stations finished and merged.');
            catch ME
                status(:) = {'FAILED'};  addLog(ME.message);  note(['Failed: ' strtok(ME.message, newline)]);
            end
            refreshTable();  return;
        end
        mine = strcmp({T.team}, teams{k});
        status(mine) = {'running'};  refreshTable();  note(sprintf('Running %s ...', T(find(mine, 1)).runner));
        drawnow;
        try
            out = evalc([T(find(mine, 1)).runner '()']);
            status(mine) = {'done'};  addLog(out);
            if s > 0
                code = taskOf(k, s).code;  keepOnly(code);
                note(sprintf('%s finished. Only the %s figure is kept open.', teams{k}, code));
            else
                note(sprintf('%s finished: all five figures are open.', teams{k}));
            end
        catch ME
            status(mine) = {'FAILED'};  addLog(ME.message);  note(['Failed: ' strtok(ME.message, newline)]);
        end
        cd(here);  refreshTable();
    end

    function keepOnly(code)
        h = findobj(0, 'Type', 'figure');
        for i = 1:numel(h)
            if ~strncmp(get(h(i), 'Name'), code, numel(code)), try, close(h(i)); catch, end, end
        end
        h = findobj(0, 'Type', 'figure');
        if ~isempty(h), figure(h(1)); end
    end

    function openInstrument()
        k = ddTask.Value;  if k == 6, k = 1; end
        try
            inst = SongdoSensorApp(k);
            note(sprintf('Instrument opened on station %s.', teams{k}));
        catch ME
            addLog(ME.message);  note('Could not open the instrument - see the log.');
        end
    end

    function runTests()
        note('Running the 10 preflight tests ...');  drawnow;
        try
            out = evalc('run_all_tests()');  addLog(out);  note('Preflight tests finished - see the log.');
        catch ME
            addLog(ME.message);  note('Test run failed - see the log.');
        end
    end

    function runMerge()
        note('Merging and validating telemetry ...');  drawnow;
        try
            out = evalc('merge_sensor_grid()');  addLog(out);  note('Telemetry merged into ../telemetry.');
        catch ME
            addLog(ME.message);  note(['Merge failed: ' strtok(ME.message, newline)]);
        end
    end

    function postReceiver()
        note('Posting the five packets to http://localhost:8080/api/v1/telemetry ...');  drawnow;
        try
            out = evalc('post_to_receiver()');  addLog(out);
            note('Post finished - 200 OK for every station means the receiver accepted the packets.');
        catch ME
            addLog(ME.message);  note('Post failed - is the receiver running? Press START MOCK RECEIVER first.');
        end
    end

    function startReceiver()
        script = fullfile(fileparts(here), 'integration', 'mock_receiver.py');
        if ispc, cmd = sprintf('start /B python "%s"', script); else, cmd = sprintf('python3 "%s" &', script); end
        [st, msg] = system(cmd);
        if st == 0, note('Mock receiver started on port 8080.'); else, note('Could not start Python.'); addLog(msg); end
    end

    function note(txt), lblState.Text = txt; addLog(['> ' txt]); end

    function addLog(txt)
        lines = splitlines(string(txt));
        lines = cellstr(lines(strlength(lines) > 0));
        v = [logArea.Value(:); lines(:)];
        if numel(v) > 400, v = v(end-399:end); end
        logArea.Value = v;
        try, scroll(logArea, 'bottom'); catch, end
        drawnow limitrate;
    end
end
