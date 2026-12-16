function palette = presentation_colors()
% PRESENTATION_COLORS  Fixed colour of each term for presentation figures,
% used by recolor_fig.
%
%   palette = presentation_colors()   % N x 2 string: [name, hex colour]
%
% Names are the variable names as phaseAvg_UI's dropdowns show them
% ("u*w", "x*w_y (tilt)", "BA: y*w_x", "inst: x*w_y", ...); recolor_fig
% turns each legend entry back into that form. A name matches a legend
% entry that is exactly the name, or ends in " - <name>" (several cases
% and several variables plotted: "<case> - <variable>"). A case label
% (e.g. "x2 wings 20deg 8Hz", as in the legend) works as a name too, for
% plots of one variable across cases.
%
% Edit freely. Defaults: Okabe-Ito colours (colour-blind safe).

palette = [
    % ---- lift terms ----
    "y*w_x",          "#0072B2"   % blue
    "x*w_y",          "#D55E00"   % vermillion
    "x*w_y (tilt)",   "#E69F00"   % orange
    "w_x & w_y",      "#009E73"   % bluish green
    "u*w",            "#CC79A7"   % reddish purple
    "(u-U)*w",        "#56B4E9"   % sky blue
    % ---- before-averaging versions ----
    "BA: y*w_x",      "#0072B2"
    "BA: u*w",        "#CC79A7"
    "BA: x*w_y (tilt)", "#E69F00"
    % ---- load cell ----
    "Load Cell",      "#000000"
    ];
end
