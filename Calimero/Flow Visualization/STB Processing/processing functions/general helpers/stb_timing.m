function on = stb_timing(set_on)
% STB_TIMING  Switch for the timing printouts in the GUIs' Live Calculate
% path (timeAvg_UI update_plot, get_Q_centroid, get_planar_avg,
% stb_load_centre). On by default.
%
%   stb_timing(false)   turn the printouts off
%   stb_timing(true)    turn them back on
%   on = stb_timing     current setting
    persistent state
    if isempty(state)
        state = true;
    end
    if nargin > 0
        state = logical(set_on);
    end
    on = state;
end
