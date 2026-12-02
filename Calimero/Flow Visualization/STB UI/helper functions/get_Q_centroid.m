function centroid = get_Q_centroid(file_name, secondary_file_name, var_name, bounds)
% GET_Q_CENTROID Live calculation of the vortex core centroid weighted by
% positive Q (Qx_y, Qx_z) or by positive Q_x (Qxcomp_y, Qxcomp_z), with
% the trim bounds and uncertainty mask in bounds.
%
%   centroid = get_Q_centroid(file_name, secondary_file_name, var_name, bounds)
%
%   file_name           - averaged file (_time_avg.mat / _phase_avg.mat):
%                         y, z and the total uncertainty
%   secondary_file_name - matching _integral.mat, which holds Q and Qx
%   var_name            - "Qx_y", "Qx_z" (weighted by Q) or
%                         "Qxcomp_y", "Qxcomp_z" (weighted by Q_x)
%   bounds              - trim limits, centre point and uncertainty mask
%                         (default_trim_bounds / timeAvg_UI Live Calc Bounds)
%
%   Same definition as calc_secondary_vals_common: positive Q (or Q_x)
%   only, on the trimmed and recentred plane (y/L, z/L), one value per
%   phase bin. Points removed by the uncertainty mask (unc_mask_region,
%   same threshold and mode as the forces) or inside the Crop Box
%   (bounds.crop_box, crop_box_region) carry no weight.

var_name = string(var_name);
switch var_name
    case {"Qx_y", "Qx_z"}
        q_name = "Q";
    case {"Qxcomp_y", "Qxcomp_z"}
        q_name = "Qx";
    otherwise
        error("get_Q_centroid: var_name must be Qx_y, Qx_z, Qxcomp_y or Qxcomp_z")
end

timing = stb_timing();
t_all = tic;
t_stage = tic;
% old flapper cases use the bounds they were analysed with
file_stem = stb_name(file_name);
bounds = old_flapper_compat("trim_bounds_for", file_stem, bounds);

file_vars = string(stb_who(file_name));
% field the mask is built from: total uncertainty, or the std of u
% (bounds.unc_mask_source, see stb_mask_var); unc_name below is that field
unc_name = stb_mask_var(file_vars, bounds);
% centre plane only, cached between calls (stb_load_centre), so changing
% the Live Calc bounds doesn't read the files again; the uncertainty is
% kept as its mean over the phase bins, all unc_mask_region uses
load_vars = {'y', 'z'};
if unc_name ~= "", load_vars{end+1} = char(unc_name); end
d = stb_load_centre(file_name, load_vars{:}, "BinMean", unc_name);

if ~ismember(q_name, string(stb_who(secondary_file_name)))
    error("get_Q_centroid: %s not in %s, reprocess the case", q_name, stb_name(secondary_file_name))
end
q = stb_load_centre(secondary_file_name, char(q_name));
t_load = toc(t_stage); t_stage = tic;

[y_tr, z_tr, Q_tr] = trim_vel_field(d.y, d.z, q.(q_name), bounds);
Q_pos = max(Q_tr, 0);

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
    Q_pos(repmat(mask, 1, 1, size(Q_pos, 3))) = 0;
end

t_mask = toc(t_stage); t_stage = tic;
y_arr = y_tr(:, 1);
z_arr = z_tr(1, :);
if endsWith(var_name, "_y")
    coord = y_tr;
else
    coord = z_tr;
end
num = squeeze(trapz(z_arr, trapz(y_arr, coord .* Q_pos, 1), 2));
den = squeeze(trapz(z_arr, trapz(y_arr, Q_pos, 1), 2));
centroid = num ./ den;
if timing
    fprintf("      [timing] get_Q_centroid %s %s: total %.3f s (who/bounds+load %.3f, trim %.3f, mask %.3f, integrate %.3f)\n", ...
        var_name, stb_name(file_name), toc(t_all), t_load, t_trim, t_mask, toc(t_stage));
end
end
