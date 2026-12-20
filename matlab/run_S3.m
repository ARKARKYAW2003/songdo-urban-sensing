function run_S3()
% RUN_S3  Team S3 runner (Central Park micro-weather, real KMA ASOS Incheon data).
% S3.m is a script that calls clear/clc/close all, so it is run in the base workspace.
here = fileparts(mfilename('fullpath'));
s3dir = strrep(fullfile(here, 'S3'), '''', '''''');
evalin('base', sprintf('cd(''%s''); S3;', s3dir));
cd(here);
end
