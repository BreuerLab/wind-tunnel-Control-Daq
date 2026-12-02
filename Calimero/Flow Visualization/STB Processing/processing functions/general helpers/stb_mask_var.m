function name = stb_mask_var(file_vars, bounds, avg_type)
% STB_MASK_VAR  Variable the force / centroid mask is built from.
%
%   name = stb_mask_var(file_vars, bounds)
%   name = stb_mask_var(file_vars, bounds, avg_type)
%
%   bounds.unc_mask_source picks the field (default "unc"):
%     "unc" - total uncertainty: mean_uncTot (time averaged files) or
%             uncTot_phase_avg (phase averaged files)
%     "std" - standard deviation of u: std_u (time averaged files, SD
%             over all frames) or u_phase_std (phase averaged files; the
%             mask averages it over the bins, i.e. the time avg of phase
%             std, as flowField_UI's Std Contours)
%   Both are fractions of the freestream speed, so bounds.unc_mask is the
%   threshold for either, and unc_mask_region applies it the same way
%   (bounds.unc_mask_mode "threshold" / "outer").
%
%   avg_type 0 / 1 picks the time / phase averaged name; without it the
%   time averaged name is used if file_vars holds it. name is "" if the
%   file has neither.

source = "unc";
if isfield(bounds, 'unc_mask_source') && strlength(string(bounds.unc_mask_source)) > 0
    source = lower(string(bounds.unc_mask_source));
end
switch source
    case "unc"
        names = ["mean_uncTot", "uncTot_phase_avg"];
    case "std"
        names = ["std_u", "u_phase_std"];
    otherwise
        error("stb_mask_var: unknown unc_mask_source ""%s"" (use ""unc"" or ""std"")", source)
end

file_vars = string(file_vars);
if nargin >= 3 && ~isempty(avg_type)
    name = names(1 + (avg_type ~= 0));
    if ~ismember(name, file_vars)
        name = "";
    end
    return
end
name = "";
for n = names
    if ismember(n, file_vars)
        name = n;
        return
    end
end
end
