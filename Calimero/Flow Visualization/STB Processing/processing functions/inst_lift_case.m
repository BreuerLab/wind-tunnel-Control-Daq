function LF = inst_lift_case(PIV_case_name, save_filepath_local, version, opts)
% INST_LIFT_CASE  Time-resolved (per-frame) wake lift of a phase-averaged
% STB case, saved for phaseAvg_UI's "force: inst" variables.
%
%   LF = inst_lift_case(PIV_case_name, save_filepath_local)
%   LF = inst_lift_case(PIV_case_name, save_filepath_local, version, opts)
%
% Every binned .vc7 frame of the case is loaded (in chunks) and its lift
% computed exactly as the phase-averaged lift of the binned method
% (calc_secondary_vals_common): trimmed to default_trim_bounds, velocity
% holes filled (nanRegionFill), the method's uncertainty mask applied,
% then get_wake_lift. Two numbers per frame:
%   lift.vortX      y*omega_x lift (N)               the value of the lift
%   lift.vortY_rate 2*rho*U^2 * int int omega_y dA   its time derivative (N/s)
%   lift.vortY_tilt_rate  2*rho*U * int int (u*omega_y - v*omega_x) dA,
%                   the same derivative from the x vorticity equation (N/s)
% phaseAvg_UI fits curves through these, wingbeat by wingbeat
% (inst_lift_wingbeats).
%
% The result is appended to the case's shared file (stb_file_paths) as
%   lift_frames.vortX       1 x num_images (N), frame order (vc7 k = frame k)
%   lift_frames.vortY_rate  1 x num_images (N/s)
%   lift_frames.vortY_tilt_rate  1 x num_images (N/s)
%   lift_frames.unc_mask    [ny nz] mask used ([] = none)
%   lift_frames.mask_source where the mask came from
%   lift_frames.method      binned method whose mask was used
%   lift_frames.bounds      trim bounds
%   lift_frames.date        when computed
% The shared file must exist (binned phase average processed first). The
% phase of each frame is the shared file's norm_frame_pos.
%
% version : binning variant (bools.version), "" = default
% opts (all optional):
%   .method           binned method whose uncertainty mask is used
%                     (default "bin")
%   .frames_per_chunk frames loaded at once (default 50)
%   .num_workers      parallel workers over the chunks (default 0)
%   .nondim, .RPCA    as in main_processing (default true, false)
%   .save             false: return LF only (default true)

    if nargin < 3 || isempty(version), version = ""; end
    if nargin < 4, opts = struct(); end
    def = struct('method', "bin", 'frames_per_chunk', 50, 'num_workers', 0, ...
        'nondim', true, 'RPCA', false, 'save', true);
    fn = fieldnames(def);
    for k = 1:numel(fn)
        if ~isfield(opts, fn{k}), opts.(fn{k}) = def.(fn{k}); end
    end
    t_all = tic;

    P = stb_file_paths(save_filepath_local, PIV_case_name, version, opts.method);
    if ~isfile(P.shared)
        error("inst_lift_case:noShared", ...
            "No shared file %s: process the binned phase average of %s first.", P.shared, PIV_case_name);
    end
    sh = load(P.shared, 'L', 'U', 'U_act', 'rho_act', 'num_images');
    speed = sh.U_act * sh.U;
    num_images = sh.num_images;
    bounds = default_trim_bounds();

    % ---- uncertainty mask of the phase-averaged forces ---------------------
    [mask, mask_source] = get_mask(P, bounds);

    % ---- frames -------------------------------------------------------------
    FR = get_case_frames(PIV_case_name);
    if FR.layout == "folder"
        file_path = FR.folders(1);
    else
        file_path = FR.vc7;
    end
    if numel(FR.vc7) < num_images
        error("inst_lift_case:frames", "%s has %d frames, the phase average used %d.", ...
            PIV_case_name, numel(FR.vc7), num_images);
    end

    n_chunk = max(1, round(opts.frames_per_chunk));
    starts = 1:n_chunk:num_images;
    chunks = arrayfun(@(s) s:min(s + n_chunk - 1, num_images), starts, 'UniformOutput', false);
    R = cell(1, numel(chunks));
    num_workers = start_pool(opts.num_workers);
    fprintf("%s: per-frame lift of %d frames in %d chunks (mask: %s)\n", ...
        PIV_case_name, num_images, numel(chunks), mask_source);

    U = sh.U; L = sh.L; rho = sh.rho_act; nondim = opts.nondim; RPCA = opts.RPCA;
    parfor (c = 1:numel(chunks), num_workers)
        R{c} = chunk_lift(file_path, nondim, U, L, chunks{c}, RPCA, bounds, mask, speed, rho);
        fprintf("  frames %d-%d done\n", chunks{c}(1), chunks{c}(end));
    end

    LF = struct();
    LF.vortX = nan(1, num_images);
    LF.vortY_rate = nan(1, num_images);
    LF.vortY_tilt_rate = nan(1, num_images);
    for c = 1:numel(chunks)
        LF.vortX(chunks{c}) = R{c}.vortX;
        LF.vortY_rate(chunks{c}) = R{c}.vortY_rate;
        LF.vortY_tilt_rate(chunks{c}) = R{c}.vortY_tilt_rate;
    end
    LF.unc_mask = mask;
    LF.mask_source = mask_source;
    LF.method = string(opts.method);
    LF.bounds = bounds;
    LF.date = string(datetime("now"));

    bad = ~isfinite(LF.vortX) | ~isfinite(LF.vortY_rate);
    if any(bad)
        fprintf("  %d of %d frames have NaN lift (NaN vorticity)\n", nnz(bad), num_images);
    end
    if opts.save
        S = struct('lift_frames', LF);
        save(P.shared, '-struct', 'S', '-append');
        fprintf("  saved lift_frames to %s (%.0f s)\n", P.shared, toc(t_all));
    end
end

% Lift of one chunk of frames, as in calc_secondary_vals_common
function out = chunk_lift(file_path, nondim, U, L, frames, RPCA, bounds, mask, speed, rho)
    data = cell(1, numel(get_STB_processing_fields()));
    [x, y, z, data{:}] = import_STB_data(file_path, nondim, U, L, frames, RPCA); %#ok<ASGLU>
    print_dim = false;  fill_nans = true;
    F = prepare_STB_wake_field(L, y, z, print_dim, data, 0, bounds, fill_nans);
    clear data
    if ~isempty(mask)
        if isequal(size(mask), [size(F.u, 1), size(F.u, 2)])
            F = apply_unc_mask(F, F.unc, [], "threshold", mask);
        else
            warning("inst_lift_case:maskSize", ...
                "Saved uncertainty mask is %s, trimmed frames are %s: no mask applied", ...
                mat2str(size(mask)), mat2str([size(F.u, 1), size(F.u, 2)]));
        end
    end
    lift = get_wake_lift(speed, L, F, true, rho);
    n = numel(frames);
    out.vortX = reshape(mean(reshape(lift.vortX, [], n), 1, "omitnan"), 1, []);
    out.vortY_rate = reshape(mean(reshape(lift.vortY_rate, [], n), 1, "omitnan"), 1, []);
    out.vortY_tilt_rate = reshape(mean(reshape(lift.vortY_tilt_rate, [], n), 1, "omitnan"), 1, []);
end

% The mask the method's phase-averaged forces used: saved in its integral
% file (unc_mask), else rebuilt from its phase-averaged uncertainty, else
% none
function [mask, source] = get_mask(P, bounds)
    mask = [];  source = "none";
    thresh = [];  mode = "threshold";
    if isfield(bounds, 'unc_mask'), thresh = bounds.unc_mask; end
    if isfield(bounds, 'unc_mask_mode'), mode = bounds.unc_mask_mode; end
    if isempty(thresh) || thresh <= 0
        source = "off (bounds.unc_mask)";
        return
    end
    if isfile(P.integral) && ismember('unc_mask', who('-file', P.integral))
        d = load(P.integral, 'unc_mask');
        mask = d.unc_mask;
        source = "unc_mask of " + P.method + " integral file";
        if isempty(mask), source = "none (empty unc_mask in " + P.method + " integral file)"; end
        return
    end
    if isfile(P.fields) && ismember('uncTot_phase_avg', who('-file', P.fields))
        d = load(P.fields, 'uncTot_phase_avg');
        s = load(P.shared, 'y', 'z');
        [~, ~, unc] = trim_vel_field(s.y, s.z, d.uncTot_phase_avg, bounds);
        mask = unc_mask_region(unc, thresh, mode);
        source = "rebuilt from " + P.method + " uncTot_phase_avg";
        return
    end
    warning("inst_lift_case:noMask", "No uncertainty mask found for %s: per-frame lift without it", P.stem);
end
