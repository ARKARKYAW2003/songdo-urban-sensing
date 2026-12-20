function status = post_to_receiver(url)
% POST_TO_RECEIVER  POST the five station packets to the mock downstream receiver and report the HTTP result.
%   >> post_to_receiver                                 % http://localhost:8080/api/v1/telemetry
% Start the receiver first (second terminal):  python integration/mock_receiver.py
% Returns a 5x1 cell of strings: 'S1 200 OK' ...   Uses webwrite (base MATLAB).
if nargin < 1, url = 'http://localhost:8080/api/v1/telemetry'; end
root = fileparts(fileparts(mfilename('fullpath')));
opt = weboptions('MediaType', 'application/json', 'Timeout', 10);   % the file text is sent unchanged
status = cell(5, 1);
for t = 1:5
    f = fullfile(root, 'telemetry', sprintf('S%d_telemetry.json', t));
    try
        resp = webwrite(url, fileread(f), opt);
        status{t} = sprintf('S%d  200 OK  (%s, %d records)', t, resp.status, resp.records);
    catch ME
        status{t} = sprintf('S%d  FAILED: %s', t, strtok(ME.message, newline));
    end
    fprintf('%s\n', status{t});
end
end
