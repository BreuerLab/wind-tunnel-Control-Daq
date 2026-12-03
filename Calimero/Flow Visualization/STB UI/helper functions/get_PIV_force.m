function [var, err, I] = get_PIV_force(file_name, case_name, force_var_name, avg_type, norm_bool, bounds)
        % bounds: trim limits and center point for trim_vel_field
        % (defaults in default_trim_bounds.m)
        %
        % I (optional 3rd output): where in the plane the force comes from.
        % I.field is the integrand of the requested force in N/m^2
        % ([ny nz] or [ny nz num_bins]; trapz over y then z gives var,
        % before norm_bool), I.y and I.z the trimmed grid (y/c, z/c, from
        % the centre point), I.L the chord. I.field is [] for forces that
        % aren't plane integrals (the omega_y lift terms). I.mask is the
        % uncertainty mask (bounds.unc_mask), [] if none.
        want_int = nargout >= 3;
        timing = stb_timing();
        t_all = tic;

        % old flapper cases (STB Round 1) use the trim bounds they were
        % analysed with (old_flapper_compat), not the new flapper ones
        file_stem = stb_name(file_name);
        bounds = old_flapper_compat("trim_bounds_for", file_stem, bounds);

        % *_tavg (e.g. lift_tavg.vortX, lift_vel_tavg): average the phase
        % averaged fields over the cycle (each bin weighted equally) into a
        % single time-averaged field, then compute the force from that field
        % (no convection axis, so terms like lift.vortY aren't defined).
        % Ignored for time-averaged (avg_type 0) files, which already are.
        tavg_bool = false;
        if contains(force_var_name, "_tavg")
            force_var_name = erase(force_var_name, "_tavg");
            tavg_bool = (avg_type == 1);
        end

        vort_bool = true;
        % velocity-only estimates (lift_vel, drag_vel) use vort_bool false;
        % lift.vel_diff is a term of the vorticity-based lift
        if endsWith(force_var_name, "_vel")
            force_var_name = extractBefore(force_var_name, "_vel");
            vort_bool = false;
        end

        % lift_uavg / drag_uavg: use the vorticity of the averaged velocity
        % (vort*_uavg) instead of the averaged per-frame vorticity
        vort_suffix = "";
        if contains(force_var_name, "_uavg")
            force_var_name = erase(force_var_name, "_uavg");
            vort_suffix = "_uavg";
        end

        % lift_ff / drag_ff: omega_y, omega_z rebuilt with the frozen-flow
        % streamwise gradients d/dx = (1/U) d/dt instead of the slab
        % derivatives (frozen_flow_gradients; zero for a time average)
        ff_bool = false;
        if contains(force_var_name, "_ff")
            force_var_name = erase(force_var_name, "_ff");
            ff_bool = true;
            if vort_suffix ~= "" || ~vort_bool
                error("get_PIV_force: _ff is only defined for the vorticity forces of the averaged per-frame vorticity")
            end
        end

        switch avg_type
            case 0
            vars = {"L","U","rho","y","z","mean_u","mean_v","mean_w"};
            if vort_bool
                vars = [vars, {"mean_vortX" + vort_suffix, "mean_vortY" + vort_suffix, "mean_vortZ" + vort_suffix}];
            end
            vars = [vars, "mean_uncTot"];
            case 1
            vars = {"L","U","U_act","rho_act","cycle_freq","y","z","u_phase_avg","v_phase_avg","w_phase_avg"};
            if vort_bool
                if vort_suffix == ""
                    vars = [vars, "vortX_phase_avg","vortY_phase_avg","vortZ_phase_avg"]; % "dudy_phase_avg", "dudz_phase_avg"
                else
                    vars = [vars, "vortX_uavg","vortY_uavg","vortZ_uavg"];
                end
            end
            vars = [vars, "uncTot_phase_avg"];
        end
        if ff_bool
            if avg_type == 0
                grad_vars = ["mean_dvdx", "mean_dwdx"];
            else
                grad_vars = ["dvdx_phase_avg", "dwdx_phase_avg"];
            end
            missing = grad_vars(~ismember(grad_vars, stb_who(file_name)));
            if ~isempty(missing)
                error("get_PIV_force: %s not in %s, needed for the frozen-flow forces", ...
                    strjoin(missing, ", "), stb_name(file_name))
            end
            vars = [vars, cellstr(grad_vars)];
        end

        % centre plane only (all trim_vel_field uses), cached between
        % calls (stb_load_centre), so changing the Live Calc bounds
        % doesn't read the files again
        t_stage = tic;
        d = stb_load_centre(file_name, vars{:});
        % Std mask (bounds.unc_mask_source = "std"): the mask is built from
        % the std of u instead of the uncertainty (which is still passed to
        % get_wake_lift as D.unc); kept as its mean over the bins, all
        % unc_mask_region uses
        mask_name = "";
        if isfield(bounds, 'unc_mask_source') && lower(string(bounds.unc_mask_source)) == "std" && ...
                isfield(bounds, 'unc_mask') && ~isempty(bounds.unc_mask) && bounds.unc_mask > 0
            mask_name = stb_mask_var(stb_who(file_name), bounds, avg_type);
            if mask_name == ""
                warning("get_PIV_force:noStd", "%s: no std of u for the Std mask; no mask applied", stb_name(file_name))
            else
                d_mask = stb_load_centre(file_name, char(mask_name), "BinMean", mask_name);
            end
        end
        t_load = toc(t_stage);
        switch avg_type
            case 0
                speed = d.U;
                density = 1.225;
            case 1
                speed = d.U_act * d.U;
                density = d.rho_act;
        end
        

        % Use frozen flow assumption, i.e. convection of vortices, to get z-axis
        if avg_type ~= 0 && ~tavg_bool
            [~, ~, freq] = parse_name(case_name);
            if freq <= 0 && isfield(d, 'cycle_freq')
                freq = d.cycle_freq;
            end
            if freq <= 0
                error("Unable to determine cycle frequency for " + string(case_name))
            end
            num_bins = size(d.u_phase_avg,4);
            period = 1 / freq;
            % actual time of each bin: the mean phase of its frames
            % (bin_placement), not the bin centre; nominal if not saved
            placement = [];
            if ismember('bin_placement', stb_who(file_name))
                p = stb_load_centre(file_name, 'bin_placement');
                placement = p.bin_placement;
            end
            t_bins = bin_times(num_bins, period, placement);
            x_conv = speed * t_bins(:)';
        else
            x_conv = 0;
            period = NaN;
        end
        
    % ------------------------------------------------------------
    % Trim velocity field before calculating integral quantities
    % -------------------------------------------------------------
    y = d.y;
    z = d.z;
    
    switch avg_type
    case 0
        u_tr = d.mean_u;
        v_tr = d.mean_v;
        w_tr = d.mean_w;
        
        if vort_bool
        vortX_tr = d.("mean_vortX" + vort_suffix);
        vortY_tr = d.("mean_vortY" + vort_suffix);
        vortZ_tr = d.("mean_vortZ" + vort_suffix);
        end
        
        unc_tr = d.mean_uncTot;
    case 1
        u_tr = d.u_phase_avg;
        v_tr = d.v_phase_avg;
        w_tr = d.w_phase_avg;
        
        if vort_bool
        if vort_suffix == ""
            vortX_tr = d.vortX_phase_avg;
            vortY_tr = d.vortY_phase_avg;
            vortZ_tr = d.vortZ_phase_avg;
        else
            vortX_tr = d.vortX_uavg;
            vortY_tr = d.vortY_uavg;
            vortZ_tr = d.vortZ_uavg;
        end
        end
    
        unc_tr = d.uncTot_phase_avg;

        if tavg_bool
            % cycle average of the phase averaged fields (bins on dim 4);
            % omitnan so a hole in one bin is filled by the other bins
            u_tr = mean(u_tr, 4, "omitnan");
            v_tr = mean(v_tr, 4, "omitnan");
            w_tr = mean(w_tr, 4, "omitnan");
            if vort_bool
            vortX_tr = mean(vortX_tr, 4, "omitnan");
            vortY_tr = mean(vortY_tr, 4, "omitnan");
            vortZ_tr = mean(vortZ_tr, 4, "omitnan");
            end
            unc_tr = mean(unc_tr, 4, "omitnan");
        end
    end

    if ff_bool
        if avg_type == 0
            dvdx_tr = d.mean_dvdx;
            dwdx_tr = d.mean_dwdx;
        else
            dvdx_tr = d.dvdx_phase_avg;
            dwdx_tr = d.dwdx_phase_avg;
            if tavg_bool
                dvdx_tr = mean(dvdx_tr, 4, "omitnan");
                dwdx_tr = mean(dwdx_tr, 4, "omitnan");
            end
        end
        [~, ~, dvdx_tr] = trim_vel_field(y, z, dvdx_tr, bounds);
        [~, ~, dwdx_tr] = trim_vel_field(y, z, dwdx_tr, bounds);
    end

    [y_tr, z_tr, u_tr] = trim_vel_field(y, z, u_tr, bounds);
    [~, ~, v_tr] = trim_vel_field(y, z, v_tr, bounds);
    [~, ~, w_tr] = trim_vel_field(y, z, w_tr, bounds);
    if vort_bool
    [~, ~, vortX_tr] = trim_vel_field(y, z, vortX_tr, bounds);
    [~, ~, vortY_tr] = trim_vel_field(y, z, vortY_tr, bounds);
    [~, ~, vortZ_tr] = trim_vel_field(y, z, vortZ_tr, bounds);
    end
    [~, ~, unc_tr] = trim_vel_field(y, z, unc_tr, bounds);
    % field the mask is built from: the uncertainty, or the std of u
    mask_tr = unc_tr;
    if mask_name ~= ""
        [~, ~, mask_tr] = trim_vel_field(y, z, d_mask.(mask_name), bounds);
    end
    
    % Fill holes in the (averaged) velocity field by Laplace interpolation
    % from surrounding data, plane by plane. A global median fill puts
    % ~freestream values into holes inside the downwash region, which
    % biases the integral of w (and hence the lift estimate).
    t_stage = tic;
    u_tr = nanRegionFill(u_tr);
    v_tr = nanRegionFill(v_tr);
    w_tr = nanRegionFill(w_tr);
    t_fill = toc(t_stage);
    t_stage = tic;

    % frozen-flow omega_y, omega_z (as calc_secondary_vals_common: from the
    % hole-filled velocity, before the uncertainty mask)
    if ff_bool
        t_ff = [];
        if numel(x_conv) >= 3, t_ff = x_conv(:) / speed; end   % x = U t
        ff_in = struct('u', u_tr, 'v', v_tr, 'w', w_tr, 'vortY', vortY_tr, 'vortZ', vortZ_tr, ...
            'dvdx', dvdx_tr, 'dwdx', dwdx_tr);
        % harmonic regression files: exact d/dt of the fitted series
        ff_opts = struct();
        if avg_type ~= 0 && ismember('hr', stb_who(file_name))
            h = stb_load_centre(file_name, 'hr');
            if isstruct(h.hr) && isfield(h.hr, 'H'), ff_opts.H = h.hr.H; end
        end
        G_ff = frozen_flow_gradients(ff_in, t_ff, period, d.L, speed, ff_opts);
        vortY_tr = G_ff.vortY_ff;
        vortZ_tr = G_ff.vortZ_ff;
    end

    D.x = x_conv; D.y = y_tr; D.z = z_tr;
    D.period = period; % wingbeat period, for the periodic time integrals
    D.u = u_tr; D.v = v_tr; D.w = w_tr;
    if vort_bool
    D.vortX = vortX_tr; D.vortY = vortY_tr; D.vortZ = vortZ_tr;
    end
    D.unc = unc_tr;

    % Uncertainty mask (bounds.unc_mask / unc_mask_mode, defaults in
    % default_trim_bounds): masked points add nothing to the forces (see
    % apply_unc_mask, unc_mask_region). With unc_mask_source = "std" it is
    % built from the std of u (mask_tr) instead; with "std" and no std in
    % the file, no mask
    unc_thresh = [];
    unc_mode = "threshold";
    if isfield(bounds, 'unc_mask'), unc_thresh = bounds.unc_mask; end
    if isfield(bounds, 'unc_mask_mode'), unc_mode = bounds.unc_mask_mode; end
    % Crop Box (bounds.crop_box, e.g. timeAvg_UI): merged with the mask
    crop = crop_box_region(y_tr, z_tr, bounds);
    if isfield(bounds, 'unc_mask_source') && lower(string(bounds.unc_mask_source)) == "std" && mask_name == ""
        unc_thresh = [];
    end
    [D, mask] = apply_unc_mask(D, mask_tr, unc_thresh, unc_mode, crop);
    t_mask = toc(t_stage); % (includes the frozen-flow gradients, if any)
    t_stage = tic;
    
    % Capture all outputs into a cell array
    % [outputs{1:2}] = get_wake_lift(speed, d.L, x, d.y, d.z, d, avg_type, vort_bool, y_cen, z_cen, density);
    if want_int
        [outputs{1:2}, ints] = get_wake_lift(speed, d.L, D, vort_bool, density);
    else
        [outputs{1:2}] = get_wake_lift(speed, d.L, D, vort_bool, density);
    end
    
    % Define your field names
    fields = {'lift', 'drag'};
    
    % Convert to a struct
    F = cell2struct(outputs, fields, 2);
    
    % Pull out the requested (possibly nested) force. Terms that
    % aren't defined for a case, e.g. lift.vortY for a time average
    % (no convection axis), are replaced with zero.
    parts = split(string(force_var_name), ".");
    var = F;
    for k = 1:numel(parts)
        if isstruct(var) && isfield(var, parts(k))
            var = var.(parts(k));
        else
            file_label = stb_name(file_name);
            fprintf("%s not defined for %s, using 0\n", force_var_name, file_label);
            var = 0;
            break
        end
    end
    err = 0;
    t_lift = toc(t_stage);
    if timing
        fprintf("      [timing] get_PIV_force %s %s: total %.3f s (load %.3f, nanRegionFill %.3f, ff+mask %.3f, get_wake_lift %.3f)\n", ...
            force_var_name, stb_name(file_name), toc(t_all), t_load, t_fill, t_mask, t_lift);
    end

    if want_int
        % same (possibly nested) name in the integrands
        if vort_bool
            G = ints;
        else
            G = struct('lift', ints.lift, 'drag', ints.drag);
        end
        field = G;
        for k = 1:numel(parts)
            if isstruct(field) && isfield(field, parts(k))
                field = field.(parts(k));
            else
                field = [];
                break
            end
        end
        if isstruct(field), field = []; end
        I.field = field;
        I.y = y_tr(:, 1).';
        I.z = z_tr(1, :);
        I.L = d.L;
        I.mask = mask; % [ny nz] logical, [] when no uncertainty mask
    end
    
    if norm_bool
        % force coefficient F / (1/2 rho U_inf^2 S), with the speed and
        % density the force was computed with (U_inf = U_act * U for phase
        % averages, U for time averages) and S the area of both wings
        % (2 * calimero_wing_area; the forces are the whole robot's). Was divided by U_act^2 (the measured /
        % nominal speed ratio, ~1) instead of U_inf^2, and by c^2.
        var = var / (0.5 * density * speed^2 * 2 * calimero_wing_area());
    end
end