% main_inst_lift.m
% Per-frame (time-resolved) wake lift of phase-averaged cases that are
% already processed (inst_lift_case), for phaseAvg_UI's "force: inst"
% variables (y*w_x, x*w_y and w_x & w_y fitted wingbeat by wingbeat).
% Loads every binned .vc7 frame of a case once and appends lift_frames to
% the case's shared file; nothing else is reprocessed. New processing can
% do the same step with bools.inst_lift = true in main_processing(_batch).

close all
cd(fileparts(mfilename('fullpath')));
addpath(genpath('../../'))
addpath(genpath('.'))
addpath(genpath('C:\Users\rgissler\Documents\MATLAB')) % readimx path
check_path_duplicates() % warn if a function name is on the path more than once

%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%
save_filepath_local = "C:\Users\rgissler\Documents\STB Processed Results\";

% Cases: names as in main_processing, or "all" for every binned
% phase-averaged case in save_filepath_local\phase_avg\ (of this version)
case_names = "all";
% case_names = ["x2_wings_20deg_8Hz", "x4_wings_20deg_8Hz"];
version = "";            % binning variant (bools.version), "" = default

skip_done = true;        % skip cases whose shared file already has lift_frames

opts = struct();
opts.method = "bin";             % binned method whose uncertainty mask is used
opts.frames_per_chunk = 50;      % frames loaded at once per worker
opts.num_workers = 8;            % 0 = serial; lower if out of memory
%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%%

if isequal(string(case_names), "all")
    listed = stb_list_phase_avg(fullfile(save_filepath_local, "phase_avg"));
    listed = listed([listed.method] == opts.method);
    case_names = strings(0);
    for k = 1:numel(listed)
        s = load(listed(k).files.shared, 'PIV_case_name');
        name = string(s.PIV_case_name);
        stem_version = "";
        if listed(k).stem ~= name, stem_version = extractAfter(listed(k).stem, name + "_"); end
        if stem_version == string(version)
            case_names(end+1) = name; %#ok<SAGROW>
        end
    end
    case_names = unique(case_names);
end
fprintf("%d case(s)\n", numel(case_names));

failed = strings(0);
t_batch = tic;
for k = 1:numel(case_names)
    name = case_names(k);
    P = stb_file_paths(save_filepath_local, name, version, opts.method);
    if skip_done && isfile(P.shared) && ismember('lift_frames', who('-file', P.shared))
        fprintf("[%d/%d] %s: lift_frames already saved, skipped\n", k, numel(case_names), name);
        continue
    end
    fprintf("\n===== [%d/%d] %s =====\n", k, numel(case_names), name);
    try
        inst_lift_case(name, save_filepath_local, version, opts);
    catch err
        failed(end+1) = name; %#ok<SAGROW>
        fprintf(2, "FAILED %s:\n%s\n", name, getReport(err));
    end
end
fprintf("\nDone in %.1f min\n", toc(t_batch) / 60);
if ~isempty(failed)
    disp("Failed (" + numel(failed) + "): " + strjoin(failed, ", "))
end
