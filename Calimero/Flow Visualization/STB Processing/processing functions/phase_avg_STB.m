function S = phase_avg_STB(file_path, U, L, save_filepath_local, PIV_case_name, num_images, bools, bounds)
tic

% Harmonic regression instead of bin averaging (bools.harmonic_reg, see
% harmonic_regression_STB). Results are saved under their own version
% name (bools.version + "_hr", or "hr") so they never overwrite the
% bin-averaged files and phaseAvg_UI lists them separately.
% binning variant (bools.version) and method name for the new file layout
% (stb_file_paths), before harmonic regression adds "_hr" to the legacy name
base_version = "";
if isfield(bools, 'version') && strlength(string(bools.version)) > 0
    base_version = string(bools.version);
end
method = binned_method_name(bools);
legacy = isfield(bools, 'legacy_files') && bools.legacy_files;
D = struct();   % DAQ data (stays empty for turbine runs)

hr = get_hr_settings(bools);
if hr.on
    if isfield(bools, 'version') && strlength(string(bools.version)) > 0
        bools.version = string(bools.version) + "_hr";
    else
        bools.version = "hr";
    end
    fprintf("Harmonic regression on: %d harmonics, saved as version '%s'\n", hr.H, bools.version);
end

% Prepare path and name for file to be saved (bools.version adds a
% version name after the case name, e.g. _coarse)
save_stem = string(PIV_case_name) + get_version_suffix(bools);
if bools.RPCA
    save_filename = save_stem + "_RPCA_phase_avg.mat";
else
    save_filename = save_stem + "_phase_avg.mat";
end
if bools.proc_vel
    save_path = fullfile(save_filepath_local, save_filename);
else
    save_path = fullfile(save_filepath_local, "phase_avg/", save_filename);
end

[amp, ~, freq] = parse_name(PIV_case_name);

% ----------------------------------------------------------------
% -------- Calculate phase averaged kinematics and power ---------
% ----------------------------------------------------------------
if ~bools.turbine
[daq_data_filename, daq_data_path] = get_daq_paths(PIV_case_name);

% Get raw data from file
load([daq_data_path daq_data_filename]);

% no load cell mounted, so blank values used
offsets = zeros(1,size(results,2));
cal_mat = zeros(6,6);

ticksPerRev = 18432;
OC_pulse_step = 4;
pulsesPerRev = ticksPerRev / OC_pulse_step;
[~, ~, voltAdj, curAdj, home_signal, pos, speed, acc, wing_pos, wing_speed, wing_acc] = ...
    process_data(results, offsets, cal_mat, ticksPerRev, OC_pulse_step, amp, true);

% Define the field names in the order they are returned by the function
fNames = {'freq_avg', 'norm_time_speed', 'phase_avg_pos', 'phase_std_pos', ...
          'phase_avg_speed', 'phase_std_speed',...
          'phase_avg_acc', 'phase_std_acc',...
          'phase_avg_wing_pos', 'phase_std_wing_pos',...
          'phase_avg_wing_speed', 'phase_std_wing_speed',...
          'phase_avg_wing_acc', 'phase_std_wing_acc',...
          'bin_count_speed', 'bin_std_speed',...
          'phase_avg_volt', 'phase_std_volt',...
          'phase_avg_cur', 'phase_std_cur'};

% Capture all outputs into a cell array
outputs = cell(1, numel(fNames));
[outputs{:}] = speed_phase_avg(results, voltAdj, curAdj, pos, speed, acc,...
                wing_pos, wing_speed, wing_acc, pulsesPerRev, bools.plot);

% Map cell array to struct fields
for i = 1:numel(fNames)
    D.(fNames{i}) = outputs{i};
end

D.phase_avg_speed_error = abs(D.phase_avg_speed - freq);
D.phase_avg_power = D.phase_avg_volt .* D.phase_avg_cur;

% Brushed DC motor parameters
mot_R = 51.4; % Ohms
mot_L = 1.8e-3; % H
mot_k = 27.4e-3; % Nm/A, torque constant
gR = 9; % gear ratio
mot_eff = 0.81; % gearbox efficiency

% Estimate motor current from voltage data using motor model

% Estimate motor voltage from current data using motor model
dt = (1/freq) / length(D.phase_avg_cur);
mechTerm = mot_k*(D.phase_avg_speed*2*pi*gR); % Nm/A = V/(speed in rad/s)
resTerm = mot_R*(D.phase_avg_cur/1000);
indTerm = mot_L*gradient(D.phase_avg_cur/1000, dt);
D.phase_avg_volt_model = mechTerm + resTerm + indTerm;
% potentially a brush voltage drop term is missing

end

% ----------------------------------------------------------------
% ------------ Calculate phase averaged STB fields ---------------
% ----------------------------------------------------------------
if bools.proc_vel
disp("-----------------------------------")
disp("Assuming num images = " + num_images)
disp("-----------------------------------")
% get bin number associated with each frame from DAQ measurements
[norm_frame_pos, tick_frame_pos, bin_ind_arr, num_bins, full_cycle, cycle_freq, num_clusters, phase_spread_ratio,...
    bin_phase_var, phase_res, bin_placement, bin_offset] = frame_to_bin(PIV_case_name, num_images, D.freq_avg, bools.turbine, bools.plot, get_bins_list(bools));

% Find matching DAQ file
[daq_data_filename, daq_data_path] = get_daq_paths(PIV_case_name);

% Get AFAM parameters associated with that trial
if ~bools.turbine
    if contains(daq_data_filename, regexpPattern('x\d')) || contains(daq_data_filename, "MPS")
        new_bool = true;
    else
        new_bool = false;
    end
    WT_d = get_wind_tunnel_data(daq_data_path, daq_data_filename, new_bool);
    if new_bool
        speed = WT_d.Speed;
        S.rho_act = WT_d.Density;
        mu = WT_d.Viscosity;
    else
        speed = WT_d.Speed_m_s_;
        S.rho_act = WT_d.Density_kg_m3_;
        mu = WT_d.Viscosity_N_s_m2_;
    end
    S.U_act = speed / U;
    S.Re = (S.rho_act * speed * L) / mu;
end
density = 1.225;

% variable preallocation
bin_count = zeros(1,num_bins);
bin_std = zeros(1,num_bins);
lift_before_avg = struct();
drag_before_avg = struct();
% velocity-only lift (u*w) and drag (get_wake_lift with vort_bool false)
lift_vel_before_avg = zeros(1,num_bins);
drag_vel_before_avg = zeros(1,num_bins);
% frame-to-frame standard deviation of the BA forces within each bin
lift_before_std = struct();
drag_before_std = struct();
lift_vel_before_std = zeros(1,num_bins);
drag_vel_before_std = zeros(1,num_bins);
% BA wake power (wake_power_frames): per frame, then averaged per bin
power_before_avg = zeros(1,num_bins);
power_before_std = zeros(1,num_bins);
fields = get_STB_processing_fields();

% Optional outputs (default on if the caller didn't set them)
calc_Q_inst = ~isfield(bools, 'Q_inst') || bools.Q_inst;
calc_vort_uavg = ~isfield(bools, 'vort_uavg') || bools.vort_uavg;
calc_div_std = ~isfield(bools, 'div_std') || bools.div_std;

% time spent in each stage, printed at the end
t_stage = struct('import', 0, 'forces', 0, 'stats', 0, 'Q_inst', 0, 'vort_uavg', 0, 'save', 0, 'hr', 0);

% Compute array of x-positions associated with each frame
% [~, ~, freq] = parse_name(PIV_case_name);
% dt = 1 / (freq * num_bins);
% x_conv = zeros(1, num_bins);
% for k = 1:num_bins
%     x_conv(k) =  -speed * dt * (k - 1); % negative sign added for ref. frame
% end
x_conv = 0;

% Values the bin loop needs (turbine runs have no wind tunnel data)
if bools.turbine
    speed = U;
    rho_act = density;
else
    rho_act = S.rho_act;
end
opts.calc_Q_inst = calc_Q_inst;
opts.calc_div_std = calc_div_std;
opts.nondim = bools.nondim;
opts.RPCA = bools.RPCA;
opts.turbine = bools.turbine;

% Bins are independent, so they can be processed in parallel. Each
% worker holds one bin's frames for every field, so lower num_workers if
% memory runs out. 0 runs the bins one after another on this client.
num_workers = 0;
if isfield(bools, 'num_workers')
    num_workers = bools.num_workers;
end
num_workers = start_pool(num_workers);

R = cell(1, num_bins);
t_loop = tic;
if ~hr.on
parfor (i = 1:num_bins, num_workers)
    bin_indices = find(bin_ind_arr == i);
    R{i} = process_bin(file_path, U, L, bin_indices, norm_frame_pos(bin_indices),...
        fields, x_conv, bounds, speed, rho_act, opts, i == 1);
    fprintf('processed bin %d/%d\n', i, num_bins);
end
else
% Harmonic regression: the bins are split between the workers, and each
% worker adds its frames to its own running sums (hr_accumulate) as it
% loads them, so no frames are kept. The per-bin statistics (std, stresses,
% per-frame forces) are computed exactly as without harmonic regression.
num_groups = max(num_workers, 1);
bin_groups = cell(1, num_groups);
for g = 1:num_groups
    bin_groups{g} = g:num_groups:num_bins;
end
R_groups = cell(1, num_groups);
hr_accs = cell(1, num_groups);
hr_H = hr.H;
parfor (g = 1:num_groups, num_workers)
    my_bins = bin_groups{g};
    R_loc = cell(1, numel(my_bins));
    acc = [];
    for j = 1:numel(my_bins)
        i = my_bins(j);
        bin_indices = find(bin_ind_arr == i);
        [R_loc{j}, acc] = process_bin(file_path, U, L, bin_indices, norm_frame_pos(bin_indices),...
            fields, x_conv, bounds, speed, rho_act, opts, i == 1, acc, hr_H);
        fprintf('processed bin %d/%d\n', i, num_bins);
    end
    R_groups{g} = R_loc;
    hr_accs{g} = acc;
end
for g = 1:num_groups
    R(bin_groups{g}) = R_groups{g};
end
clear R_groups
end
t_loop = toc(t_loop);

% ----- Gather the per-bin results -----
x = R{1}.x; y = R{1}.y; z = R{1}.z;
grid_size = [size(x,1), size(x,2), size(x,3), num_bins];

% The 4-D (x, y, z, bin) fields are assembled one at a time, each bin's
% copy freed as it's copied in, so at most one extra field is in memory on
% top of the per-bin results (allocating every field up front needed about
% twice the memory and ran out on 64 GB).
for f = 1:length(fields)
    [S.([fields{f} '_phase_avg']), R] = gather_bins(R, grid_size, 'avg', f);
    [S.([fields{f} '_phase_std']), R] = gather_bins(R, grid_size, 'std', f);
end
stress_names = fieldnames(R{1}.stress);
for k = 1:length(stress_names)
    [S.(stress_names{k}), R] = gather_bins(R, grid_size, 'stress', stress_names{k});
end
Q_names = {'Qx_inst_avg', 'Qy_inst_avg', 'Qz_inst_avg', 'Q_inst_avg',...
    'Qx_inst_std', 'Qy_inst_std', 'Qz_inst_std', 'Q_inst_std'};
if calc_Q_inst
    for k = 1:length(Q_names)
        [S.(Q_names{k}), R] = gather_bins(R, grid_size, 'Q', k);
    end
end
if calc_div_std
    [S.div_phase_std, R] = gather_bins(R, grid_size, 'div_std', []);
end

if ~bools.turbine
    lift_fields = fieldnames(R{1}.lift);
    drag_fields = fieldnames(R{1}.drag);
    for f = 1:length(lift_fields)
        lift_before_avg.(lift_fields{f}) = zeros(1,num_bins);
        lift_before_std.(lift_fields{f}) = zeros(1,num_bins);
    end
    for f = 1:length(drag_fields)
        drag_before_avg.(drag_fields{f}) = zeros(1,num_bins);
        drag_before_std.(drag_fields{f}) = zeros(1,num_bins);
    end
end

% per-frame forces and phases, for harmonic regression of the forces
frame_phi = [];
frame_vals = struct();

for i = 1:num_bins
    B = R{i};
    R{i} = []; % free memory as we go
    if hr.on && ~bools.turbine
        frame_phi = [frame_phi, B.frames.phi]; %#ok<AGROW>
        frame_vals = append_frame_vals(frame_vals, B.frames.vals);
    end
    bin_count(i) = B.bin_count;
    bin_std(i) = B.bin_std;

    if ~bools.turbine
        for f = 1:length(lift_fields)
            lift_before_avg.(lift_fields{f})(i) = B.lift.(lift_fields{f});
            lift_before_std.(lift_fields{f})(i) = B.lift_std.(lift_fields{f});
        end
        for f = 1:length(drag_fields)
            drag_before_avg.(drag_fields{f})(i) = B.drag.(drag_fields{f});
            drag_before_std.(drag_fields{f})(i) = B.drag_std.(drag_fields{f});
        end
        lift_vel_before_avg(i) = B.lift_vel;
        drag_vel_before_avg(i) = B.drag_vel;
        lift_vel_before_std(i) = B.lift_vel_std;
        drag_vel_before_std(i) = B.drag_vel_std;
        power_before_avg(i) = B.power;
        power_before_std(i) = B.power_std;
    end

    t_stage.import = t_stage.import + B.t.import;
    t_stage.forces = t_stage.forces + B.t.forces;
    t_stage.stats = t_stage.stats + B.t.stats;
    t_stage.Q_inst = t_stage.Q_inst + B.t.Q_inst;
end
clear R B

% Harmonic regression: replace the bin averages with the fitted fields at
% the bin centres, so everything downstream (secondary values, phaseAvg_UI)
% works unchanged. std, Reynolds stresses and Q_inst stay per bin. The BA
% force SDs (*_before_std) become the scatter of the per-frame forces
% about the fitted curve (RMS residual of each bin's frames, see
% hr_fit_scalar), the +/- 1 SD band phaseAvg_UI draws; the scatter about
% the bin means is kept in S.hr.bin_before_std.
if hr.on
t0 = tic;
phi_centres = bin_offset + ((1:num_bins) - 0.5) / num_bins;
hr_opts = struct('H', hr.H, 'save_coef', hr.save_coef);
HR = harmonic_regression_STB(hr_accs, fields, phi_centres, frame_vals, frame_phi, hr_opts);
clear hr_accs

for f = 1:length(fields)
    S.([fields{f} '_phase_avg']) = HR.fields.(fields{f});
    HR.fields.(fields{f}) = []; % free as we go
    if hr.save_coef
        S.([fields{f} '_hr_coef']) = HR.coef.(fields{f});
    end
end

if ~bools.turbine
    for f = 1:length(lift_fields)
        lift_before_avg.(lift_fields{f}) = HR.scalars.lift.(lift_fields{f});
    end
    for f = 1:length(drag_fields)
        drag_before_avg.(drag_fields{f}) = HR.scalars.drag.(drag_fields{f});
    end
    lift_vel_before_avg = HR.scalars.lift_vel;
    drag_vel_before_avg = HR.scalars.drag_vel;
    power_before_avg = HR.scalars.power;

    % SD about the fit replaces the SD about the bin mean (S.hr is set
    % below, from HR.info)
    hr_bin_before_std = struct('lift_before_std', lift_before_std, ...
        'drag_before_std', drag_before_std, ...
        'lift_vel_before_std', lift_vel_before_std, ...
        'drag_vel_before_std', drag_vel_before_std, ...
        'power_before_std', power_before_std);
    for f = 1:length(lift_fields)
        lift_before_std.(lift_fields{f}) = HR.scalar_std_phase.lift.(lift_fields{f});
    end
    for f = 1:length(drag_fields)
        drag_before_std.(drag_fields{f}) = HR.scalar_std_phase.drag.(drag_fields{f});
    end
    lift_vel_before_std = HR.scalar_std_phase.lift_vel;
    drag_vel_before_std = HR.scalar_std_phase.drag_vel;
    power_before_std = HR.scalar_std_phase.power;
end

% The fitted fields sit exactly at the bin centres
S.bin_placement_frames = bin_placement; % where the frames themselves sat
bin_placement = zeros(1, num_bins);

S.hr = HR.info;
S.hr.freq = cycle_freq;
S.hr.bin_offset = bin_offset;
S.hr.scalar_coef = HR.scalar_coef;
S.hr.scalar_std = HR.scalar_std;
S.hr.scalar_std_phase = HR.scalar_std_phase;
if ~bools.turbine
    S.hr.bin_before_std = hr_bin_before_std;
    S.hr.before_std_type = "residual"; % phaseAvg_UI: *_before_std is about the fit
end
clear HR
t_stage.hr = toc(t0);
end

% Vorticity of the phase-averaged velocity (in addition to the average of
% the per-frame vorticity, vort*_phase_avg)
if calc_vort_uavg
t0 = tic;
[S.vortX_uavg, S.vortY_uavg, S.vortZ_uavg] = vorticity_of_mean_velocity(x, y, z,...
    S.u_phase_avg, S.v_phase_avg, S.w_phase_avg,...
    S.uncU_phase_avg, S.uncV_phase_avg, S.uncW_phase_avg);
t_stage.vort_uavg = toc(t0);
end

% Add metadata to the struct
S.x = x; S.y = y; S.z = z; S.L = L; S.U = U; S.rho = density; S.cycle_freq = cycle_freq;
S.num_bins = num_bins; S.tick_frame_pos = tick_frame_pos; S.full_cycle = full_cycle;
S.bin_ind_arr = bin_ind_arr; S.bin_count = bin_count; S.bin_std = bin_std;
S.bin_phase_var = bin_phase_var; S.phase_res = phase_res; S.bin_placement = bin_placement; % % of bin width
S.num_clusters = num_clusters; S.phase_spread_ratio = phase_spread_ratio;
S.PIV_case_name = PIV_case_name;
% for the shared file: every frame's phase, the bin offset, the frames used
S.norm_frame_pos = norm_frame_pos; S.bin_offset = bin_offset; S.num_images = num_images;
try
    S.frame_table = get_case_frames(PIV_case_name);
catch
    S.frame_table = struct();
end

if ~bools.turbine
% BA tilting omega_y lift (BA: x*w_y (tilt)): time integral of the
% bin-averaged per-frame tilting rate (lift_before_avg.vortY_tilt_rate),
% so the correlations <u'w_y'> and <v'w_x'> within each bin are kept
% (lift.vortY_tilt in the _integral file uses the phase-averaged fields).
% Same bin times, periodic mean removal and integral as get_wake_lift.
% No SD: a per-frame SD of a time integral has no meaning (the band uses
% lift_before_std.vortY_tilt_rate, see particle_integrals_case).
if isfield(lift_before_avg, 'vortY_tilt_rate')
    t_ba = bin_times(num_bins, 1/freq, bin_placement);
    rate_ba = double(lift_before_avg.vortY_tilt_rate(:));
    rate_ba = rate_ba - periodic_mean(rate_ba, t_ba(:), 1/freq);
    lift_before_avg.vortY_tilt = reshape(cumtrapz(t_ba(:), rate_ba), 1, []);
end

% before-averaging (BA) forces: computed per frame, then averaged per bin
S.lift_before_avg = lift_before_avg; S.drag_before_avg = drag_before_avg;
S.lift_vel_before_avg = lift_vel_before_avg; S.drag_vel_before_avg = drag_vel_before_avg;
% their frame-to-frame standard deviation within each bin (same nesting)
S.lift_before_std = lift_before_std; S.drag_before_std = drag_before_std;
S.lift_vel_before_std = lift_vel_before_std; S.drag_vel_before_std = drag_vel_before_std;
% BA wake power (power of each frame averaged per bin, so it includes the
% frame-to-frame fluctuations) and its frame-to-frame SD
S.power_before_avg = power_before_avg; S.power_before_std = power_before_std;
end

% Save: shared file (DAQ, binning, grid, frames) and this method's flow
% fields (stb_file_paths); the integral file follows in
% calc_secondary_vals_phase. With bools.legacy_files (default false; nothing
% reads them any more) the old combined file is written as well.
t0 = tic;
P = stb_file_paths(save_filepath_local, PIV_case_name, base_version, method);
if ~isfolder(P.dir), mkdir(P.dir); end
[Sh, Sf] = split_phase_avg_struct(S, D);
Sf.method = method;  Sf.version = base_version;
disp("Saving shared data to: " + P.shared)
save_STB_struct(P.shared, Sh, bools);
disp("Saving " + method + " flow fields to: " + P.fields)
save_STB_struct(P.fields, Sf, bools);
clear Sh Sf
if legacy
    disp("Saving legacy combined file to: " + save_path)
    save_STB_struct(save_path, S, bools);
end
t_stage.save = toc(t0);
bools.stb_paths = P;   % calc_secondary_vals_phase saves the integral file there

fprintf('Processing and saving data took %.4f seconds.\n', toc);
if num_workers > 0
    fprintf('  bin loop (%d workers, wall clock): %.1f s; stage times below are summed over workers\n',...
        num_workers, t_loop);
end
fprintf(['  load (import_STB_data): %.1f s\n  per-frame forces: %.1f s\n' ...
    '  phase avg / std / stresses: %.1f s\n  Q_inst_avg: %.1f s\n' ...
    '  vorticity of mean velocity: %.1f s\n  save: %.1f s\n'], ...
    t_stage.import, t_stage.forces, t_stage.stats, t_stage.Q_inst, ...
    t_stage.vort_uavg, t_stage.save);
if hr.on
    fprintf('  harmonic regression solve: %.1f s (accumulating is included above)\n', t_stage.hr);
end

% Calculate secondary values (Q, power, integral values) and save in
% separate file
calc_secondary_vals_phase(S, D, bools, save_filepath_local, bounds);

else

% load in processed velocity field struct from an earlier run: the new
% layout (shared + fields, with the per-frame-averaged forces from the
% integral file) if it exists, else the legacy combined file
P = stb_file_paths(save_filepath_local, PIV_case_name, base_version, method);
if isfile(P.shared) && isfile(P.fields)
    S = merge_stb_structs(load(P.shared), load(P.fields));
    if isfile(P.integral)
        [~, before_avg] = stb_shared_names();
        vars = who('-file', char(P.integral));
        have = before_avg(ismember(before_avg, vars));
        if ~isempty(have), S = merge_stb_structs(S, load(P.integral, have{:})); end
    end
    bools.stb_paths = P;
else
    S = load(save_path);
end

% Calculate secondary values (Q, power, integral values) and save in
% separate file
calc_secondary_vals_phase(S, D, bools, save_filepath_local, bounds);
end
end

% "_<version>" from bools.version, "" for the default version
function suffix = get_version_suffix(bools)
suffix = "";
if isfield(bools, 'version') && strlength(string(bools.version)) > 0
    suffix = "_" + string(bools.version);
end
end

% Bin counts for findBestNumBins2 to search, from bools.bin_range
% ([min max]); [] = frame_to_bin's default
function bins_list = get_bins_list(bools)
bins_list = [];
if isfield(bools, 'bin_range') && ~isempty(bools.bin_range)
    r = round(bools.bin_range);
    if any(r < 1) || r(1) > r(end)
        error("bools.bin_range must be [min max] with 1 <= min <= max, got %s", mat2str(bools.bin_range))
    end
    bins_list = r(1):r(end);
end
end

% Process one phase bin: load its frames, compute the phase average,
% standard deviation, Reynolds stresses, per-frame forces and (optionally)
% per-frame Q averaged over the bin. Runs on a parallel worker.
% With harmonic regression (acc and hr_H given), the frames are also added
% to the regression sums acc, and the per-frame forces and phases are
% returned in B.frames so the forces can be fitted too.
function [B, acc] = process_bin(file_path, U, L, bin_indices, bin_frame_pos, fields, x_conv, bounds,...
    speed, rho_act, opts, print_dim_bool, acc, hr_H)
use_hr = nargin >= 14;
if ~use_hr, acc = []; end

B.bin_count = length(bin_indices);
B.bin_std = std(bin_frame_pos)*100;
B.t = struct('import', 0, 'forces', 0, 'stats', 0, 'Q_inst', 0);

data = cell(1, length(fields));
t0 = tic;
[x, y, z, data{:}] = import_STB_data(file_path, opts.nondim, U, L, bin_indices, opts.RPCA);
B.t.import = toc(t0);
B.x = x; B.y = y; B.z = z;

% Forces on each frame, then averaged over the bin
t0 = tic;
if ~opts.turbine
    F = prepare_STB_wake_field(L, y, z, print_dim_bool, data, x_conv, bounds); % trimming fields
    [lift_vals, drag_vals] = get_wake_lift(speed, L, F, true, rho_act);
    [lift_vel_vals, drag_vel_vals] = get_wake_lift(speed, L, F, false, rho_act);
    power_vals = wake_power_frames(F, rho_act); % BA wake power, 1 x frames
    clear F

    % SD: frame-to-frame scatter of the per-frame values (each frame's
    % value averaged over any other dimensions first, see per_frame)
    n = B.bin_count;
    lift_fields = fieldnames(lift_vals);
    for f = 1:length(lift_fields)
        cur_vals = lift_vals.(lift_fields{f});
        B.lift.(lift_fields{f}) = mean(cur_vals(:), "omitnan");
        B.lift_std.(lift_fields{f}) = std(per_frame(cur_vals, n), 0, "omitnan");
    end
    drag_fields = fieldnames(drag_vals);
    for f = 1:length(drag_fields)
        cur_vals = drag_vals.(drag_fields{f});
        B.drag.(drag_fields{f}) = mean(cur_vals(:), "omitnan");
        B.drag_std.(drag_fields{f}) = std(per_frame(cur_vals, n), 0, "omitnan");
    end
    B.lift_vel = mean(lift_vel_vals(:), "omitnan");
    B.drag_vel = mean(drag_vel_vals(:), "omitnan");
    B.lift_vel_std = std(per_frame(lift_vel_vals, n), 0, "omitnan");
    B.drag_vel_std = std(per_frame(drag_vel_vals, n), 0, "omitnan");
    B.power = mean(power_vals, "omitnan");
    B.power_std = std(power_vals, 0, "omitnan");

    if use_hr
        B.frames.phi = reshape(bin_frame_pos, 1, []);
        for f = 1:length(lift_fields)
            B.frames.vals.lift.(lift_fields{f}) = per_frame(lift_vals.(lift_fields{f}), n);
        end
        for f = 1:length(drag_fields)
            B.frames.vals.drag.(drag_fields{f}) = per_frame(drag_vals.(drag_fields{f}), n);
        end
        B.frames.vals.lift_vel = per_frame(lift_vel_vals, n);
        B.frames.vals.drag_vel = per_frame(drag_vel_vals, n);
        B.frames.vals.power = power_vals;
    end
end
B.t.forces = toc(t0);

% Phase average and standard deviation of every field
t0 = tic;
B.avg = cell(1, length(fields));
B.std = cell(1, length(fields));
for f = 1:length(fields)
    B.avg{f} = mean(data{f}, 4, "omitnan");
    B.std{f} = std(data{f}, 0, 4, "omitnan");
end

% Velocity fluctuations for Reynolds stress calculation
u_fluc = data{1} - B.avg{1};
v_fluc = data{2} - B.avg{2};
w_fluc = data{3} - B.avg{3};
wx_fluc = data{5} - B.avg{5};
wy_fluc = data{6} - B.avg{6};

% Normal stresses
B.stress.uu_stress = mean(u_fluc .* u_fluc, 4, "omitnan");
B.stress.vv_stress = mean(v_fluc .* v_fluc, 4, "omitnan");
B.stress.ww_stress = mean(w_fluc .* w_fluc, 4, "omitnan");
% Shear stresses
B.stress.uv_stress = mean(u_fluc .* v_fluc, 4, "omitnan");
B.stress.uw_stress = mean(u_fluc .* w_fluc, 4, "omitnan");
B.stress.vw_stress = mean(v_fluc .* w_fluc, 4, "omitnan");
% Fluctuation terms related to force calculation
B.stress.u_wx_stress = mean(u_fluc .* wx_fluc, 4, "omitnan");
B.stress.u_wy_stress = mean(u_fluc .* wy_fluc, 4, "omitnan");

% Divergence of each frame's velocity field (du/dx + dv/dy + dw/dz), and
% its frame-to-frame standard deviation within the bin (div_phase_std).
% Its bin average equals the div saved in the _integral file.
if opts.calc_div_std
    div_frames = data{strcmp(fields, 'dudx')} + data{strcmp(fields, 'dvdy')} +...
        data{strcmp(fields, 'dwdz')};
    B.div_std = std(div_frames, 0, 4, "omitnan");
    clear div_frames
end
B.t.stats = toc(t0);

% Q on each instantaneous field, then averaged over the bin, with its
% frame-to-frame standard deviation
if opts.calc_Q_inst
    t0 = tic;
    B.Q = cell(1, 8);
    [B.Q{:}] = inst_Q_avg(data{1}, data{2}, data{3}, x, y, z);
    B.t.Q_inst = toc(t0);
end

% Harmonic regression sums (time counted with the stats)
if use_hr
    t0 = tic;
    acc = hr_accumulate(acc, data, bin_frame_pos, hr_H);
    B.t.stats = B.t.stats + toc(t0);
end
end

% One value per frame from a get_wake_lift output (frames along the last
% dimension; any other dimensions, e.g. x planes, are averaged like the
% bin average does). Row vector of length n.
function v = per_frame(vals, n)
v = mean(reshape(vals, [], n), 1, "omitnan");
end

% Append one bin's per-frame force values to the running struct
function out = append_frame_vals(out, new)
names = fieldnames(new);
for k = 1:numel(names)
    val = new.(names{k});
    if isstruct(val)
        sub = fieldnames(val);
        for j = 1:numel(sub)
            if isfield(out, names{k}) && isfield(out.(names{k}), sub{j})
                out.(names{k}).(sub{j}) = [out.(names{k}).(sub{j}), val.(sub{j})];
            else
                out.(names{k}).(sub{j}) = val.(sub{j});
            end
        end
    else
        if isfield(out, names{k})
            out.(names{k}) = [out.(names{k}), val];
        else
            out.(names{k}) = val;
        end
    end
end
end

% Harmonic regression settings from bools (all optional)
%   bools.harmonic_reg  - true to fit harmonics instead of bin averaging
%   bools.num_harmonics - wingbeat harmonics in the fit (default 10)
%   bools.hr_save_coef  - also save the coefficients (<field>_hr_coef,
%                         [nx ny nz 2H+1]) for evaluating the fit or its
%                         exact time derivative at any phase later with
%                         harmonic_eval; large files (default false)
function hr = get_hr_settings(bools)
hr.on = isfield(bools, 'harmonic_reg') && bools.harmonic_reg;
hr.H = 10;
if isfield(bools, 'num_harmonics') && ~isempty(bools.num_harmonics)
    hr.H = round(bools.num_harmonics);
end
if hr.H < 1
    error("bools.num_harmonics must be at least 1, got %g", bools.num_harmonics)
end
hr.save_coef = isfield(bools, 'hr_save_coef') && bools.hr_save_coef;
end

% One 4-D (x, y, z, bin) field from the per-bin results R, freeing each
% bin's copy as it goes. kind: 'avg' / 'std' / 'Q' (cell, index key),
% 'stress' (struct, field name key) or 'div_std' (array).
function [A, R] = gather_bins(R, grid_size, kind, key)
    A = zeros(grid_size);
    for i = 1:numel(R)
        switch kind
            case {'avg', 'std', 'Q'}
                A(:,:,:,i) = R{i}.(kind){key};
                R{i}.(kind){key} = [];
            case 'stress'
                A(:,:,:,i) = R{i}.stress.(key);
                R{i}.stress.(key) = [];
            otherwise
                A(:,:,:,i) = R{i}.(kind);
                R{i}.(kind) = [];
        end
    end
end
