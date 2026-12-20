function run_all_scenarios()
% RUN_ALL_SCENARIOS  Run Teams S1-S5 (25 scenarios) and merge all telemetry into ../telemetry/.
%   >> cd matlab; run_all_scenarios
% All five runners are standalone (base MATLAB, no course package needed).
% One team failing never stops the others; its existing telemetry file is still merged.
here = fileparts(mfilename('fullpath'));  cd(here);
if exist('setup_project', 'file') == 2
    try, setup_project; catch ME, warning('run_all_scenarios:setup', 'setup_project failed: %s', ME.message); end
    cd(here);
end
runners = {'S1', @run_S1_complete; 'S2', @run_S2; 'S3', @run_S3; 'S4', @run_S4; 'S5', @run_S5};
status = cell(size(runners,1), 1);
for i = 1:size(runners,1)
    fprintf('\n##### %s #####\n', runners{i,1});
    try
        runners{i,2}();
        status{i} = 'OK';
    catch ME
        status{i} = ['FAILED: ' strtok(ME.message, newline)];
        fprintf(2, '[%s] %s\n', runners{i,1}, ME.message);
    end
    close all force;  cd(here);
end
fprintf('\n=== Merging Sensor Grid telemetry ===\n');
merge_sensor_grid();
fprintf('\n=== Run summary ===\n');
for i = 1:size(runners,1), fprintf('%s  %s\n', runners{i,1}, status{i}); end
end
