function summary = merge_sensor_grid()
% MERGE_SENSOR_GRID  Collect the five team telemetry files, validate each against Sensor Grid
% schema 1.0 (handbook sec. 5.3), and write the combined files into ../telemetry/.
%   SensorGrid_ALL.json : {schema_version, generated_at, packet_count, packets:[...station packets...]}
%   SensorGrid_ALL.csv  : station_id + the six record columns, all teams stacked
% If a team wrote its file in several places (e.g. S2 via the course package), the NEWEST file is used.
here = fileparts(mfilename('fullpath'));  root = fileparts(here);
tel = fullfile(root, 'telemetry');  if ~exist(tel, 'dir'), mkdir(tel); end
cand = {
  'S1', 'STATION_CONVENSIA',              {fullfile(root,'outputs','S1_telemetry.json')};
  'S2', 'STATION_TECHNOPARK_ACOUSTIC',    {fullfile(root,'outputs','S2_telemetry.json'), fullfile(root,'results','S2_telemetry.json'), ...
                                           fullfile(here,'results','S2_telemetry.json'), fullfile(root,'data','results','S2_telemetry.json'), ...
                                           fullfile(here,'S2_telemetry.json'), fullfile(root,'S2_telemetry.json')};
  'S3', 'STATION_CENTRAL_PARK_WEATHER',   {fullfile(here,'S3','S3_output','S3_centralpark_weather.json')};
  'S4', 'STATION_TECHNOPARK_AIRQUALITY',  {fullfile(root,'outputs','S4_telemetry.json')};
  'S5', 'STATION_WATERFRONT_CANAL',       {fullfile(root,'outputs','S5_telemetry.json')} };
need = {'timestamp','channel','raw_value','filtered_value','unit','quality_flag'};
okFlags = {'GOOD','DROPOUT','OUT_OF_RANGE','SUSPECT_JUMP'};
packets = {};  allRows = cell(0, 7);
summary = struct('team', {}, 'station_id', {}, 'records', {}, 'valid', {}, 'file', {});
for i = 1:size(cand,1)
    team = cand{i,1};  sid = cand{i,2};  f = newest(cand{i,3});
    if isempty(f), warning('merge_sensor_grid:missing', '%s telemetry not found - skipped', team); continue; end
    txt = fileread(f);  d = jsondecode(txt);
    R = d.records;  if iscell(R), R = [R{:}]; end
    msg = {};
    if ~strcmp(d.schema_version, '1.0'), msg{end+1} = 'schema_version'; end %#ok<AGROW>
    if ~strcmp(d.station_id, sid),       msg{end+1} = 'station_id'; end %#ok<AGROW>
    if isempty(R) || ~all(ismember(need, fieldnames(R))), msg{end+1} = 'record fields'; %#ok<AGROW>
    elseif ~all(ismember({R.quality_flag}, okFlags)),     msg{end+1} = 'quality_flag'; end %#ok<AGROW>
    ok = isempty(msg);
    fprintf('%s  %-30s %5d records  schema %s %s\n', team, d.station_id, numel(R), tern(ok,'OK','FAIL'), strjoin(msg, ','));
    summary(end+1) = struct('team', team, 'station_id', d.station_id, 'records', numel(R), 'valid', ok, 'file', f); %#ok<AGROW>
    copyfile(f, fullfile(tel, [team '_telemetry.json']));
    c = [f(1:end-5) '.csv'];                                   % same name, .csv
    if ~isfile(c), c = fullfile(fileparts(f), 'S3_centralpark_weather.csv'); end
    if isfile(c), copyfile(c, fullfile(tel, [team '_telemetry.csv'])); end
    packets{end+1} = d; %#ok<AGROW>
    if ok
        for k = 1:numel(R)
            allRows(end+1,:) = {sid, R(k).timestamp, R(k).channel, R(k).raw_value, R(k).filtered_value, R(k).unit, R(k).quality_flag}; %#ok<AGROW>
        end
    end
end
gen = datetime('now', 'TimeZone', 'UTC');  gen.Format = 'yyyy-MM-dd''T''HH:mm:ss''Z''';
bundle = struct('schema_version', '1.0', 'generated_at', char(gen), 'packet_count', numel(packets), 'packets', {packets});
fid = fopen(fullfile(tel, 'SensorGrid_ALL.json'), 'w');  assert(fid >= 0, 'Cannot write SensorGrid_ALL.json');
fprintf(fid, '%s', jsonencode(bundle, 'PrettyPrint', true));  fclose(fid);
T = cell2table(allRows, 'VariableNames', {'station_id','timestamp','channel','raw_value','filtered_value','unit','quality_flag'});
writetable(T, fullfile(tel, 'SensorGrid_ALL.csv'));
fprintf('Merged %d packets, %d records -> %s\n', numel(packets), height(T), tel);
if ~all([summary.valid]), warning('merge_sensor_grid:invalid', 'Some packets failed validation - see messages above.'); end
end

function f = newest(c)
f = '';  best = -inf;
for i = 1:numel(c)
    if isfile(c{i})
        dd = dir(c{i});
        if dd.datenum > best, best = dd.datenum;  f = c{i}; end
    end
end
end

function s = tern(c, a, b)
if c, s = a; else, s = b; end
end
