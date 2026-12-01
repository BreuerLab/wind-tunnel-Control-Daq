function avg = get_planar_avg(file_name, var_name, bounds)
% GET_PLANAR_AVG Live calculation of the planar average of a velocity or
% vorticity component (u_avg, v_avg, w_avg, vortX_avg, vortY_avg,
% vortZ_avg) or of the vorticity magnitude (vortTot_avg, from mean_vortTot
% / vortTot_phase_avg) with the trim bounds, uncertainty mask and Crop Box
% in bounds.
%
%   avg = get_planar_avg(file_name, var_name, bounds)
%
%   file_name - averaged file (_time_avg.mat / _phase_avg.mat): y, z, the
%               field (mean_u / u_phase_avg, mean_vortX / vortX_phase_avg,
%               ...) and the total uncertainty
%   var_name  - "u_avg", "v_avg", "w_avg", "vortX_avg", "vortY_avg",
%               "vortZ_avg" or "vortTot_avg"
%   bounds    - trim limits, centre point, uncertainty mask and Crop Box
%               (default_trim_bounds / timeAvg_UI Live Calc Bounds)
%
%   Same definition as calc_secondary_vals_common (mean over the trimmed,
%   recentred centre plane, one value per phase bin). Points removed by
%   the uncertainty mask (unc_mask_region, same threshold and mode as the
%   forces) or inside the Crop Box (crop_box_region) are treated as
%   undisturbed freestream, as for the forces (apply_unc_mask): u = -1
%   (x points upstream, nondimensional), v = w = 0, zero vorticity; they
%   are still part of the plane the average is taken over. Remaining
%   holes (NaN) are left out of the average.

var_name = string(var_name);
comps = ["u_avg", "v_avg", "w_avg", "vortX_avg", "vortY_avg", "vortZ_avg", "vortTot_avg"];
if ~ismember(var_name, comps)
    error("get_planar_avg: var_name must be one of %s", strjoin(comps, ", "))
end
comp = extractBefore(var_name, "_avg"); % u, v, w, vortX, vortY, vortZ, vortTot
% value of a masked (freestream) point
masked_value = 0;
if comp == "u"
    masked_value = -1;
end

timing = stb_timing();
t_all = tic;
t_stage = tic;
% old flapper cases use the bounds they were analysed with
bounds = old_flapper_compat("trim_bounds_for", stb_name(file_name), bounds);

file_vars = string(stb_who(file_name));
if ismember("mean_" + comp, file_vars)
    field_name = "mean_" + comp;         % time average
elseif ismember(comp + "_phase_avg", file_vars)
    field_name = comp + "_phase_avg";    % phase average
else
    error("get_planar_avg: no %s in %s", comp, stb_name(file_name))
end
% field the mask is built from: total uncertainty, or the std of u
% (bounds.unc_mask_source, see stb_mask_var); unc_name below is that field
unc_name = stb_mask_var(file_vars, bounds);
% centre plane only, cached between calls (stb_load_centre), so changing
% the Live Calc bounds doesn't read the files again; the uncertainty is
% kept as its mean over the phase bins, all unc_mask_region uses
load_vars = {'y', 'z', char(field_name)};
if unc_name ~= "", load_vars{end+1} = char(unc_name); end
d = stb_load_centre(file_name, load_vars{:}, "BinMean", unc_name);
t_load = toc(t_stage); t_stage = tic;

[y_tr, z_tr, field_tr] = trim_vel_field(d.y, d.z, d.(field_name), bounds);

t_trim = toc(t_stage); t_stage = tic;
thresh = [];
mode = "threshold";
if isfield(bounds, 'unc_mask'), thresh = bounds.unc_mask; end
if isfield(bounds, 'unc_mask_mode'), mode = bounds.unc_mask_mode; end
mask = [];
if unc_name ~= "" && ~isempty(thresh) && thresh > 0
    [~, ~, unc_tr] = trim_vel_field(d.y, d.z, d.(unc_name), bounds);
    mask = unc_mask_region(unc_tr, thresh, mode);
end
% Crop Box, merged with the uncertainty mask (as for the forces)
crop = crop_box_region(y_tr, z_tr, bounds);
if ~isempty(crop)
    if isempty(mask) || ~isequal(size(mask), size(crop))
        mask = crop;
    else
        mask = mask | crop;
    end
end
if ~isempty(mask)
    field_tr(repmat(mask, 1, 1, size(field_tr, 3))) = masked_value;
end

t_mask = toc(t_stage); t_stage = tic;
avg = squeeze(mean(field_tr, [1, 2], "omitnan"));
if timing
    fprintf("      [timing] get_planar_avg %s %s: total %.3f s (who/bounds+load %.3f, trim %.3f, mask %.3f, integrate %.3f)\n", ...
        var_name, stb_name(file_name), toc(t_all), t_load, t_trim, t_mask, toc(t_stage));
end
end
