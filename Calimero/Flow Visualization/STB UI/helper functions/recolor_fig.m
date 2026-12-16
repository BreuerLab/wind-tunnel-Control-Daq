function fig = recolor_fig(src, varargin)
% RECOLOR_FIG  Give the curves of a saved phaseAvg_UI figure fixed colours
% (e.g. one colour per term throughout a presentation), with their shaded
% SD bands in the matching lighter colour.
%
%   fig = recolor_fig("lift.fig")             % palette from presentation_colors
%   fig = recolor_fig(fig_handle)             % an open figure ([] = gcf)
%   recolor_fig("lift.fig", "Save", "lift_pres.fig", "Export", "lift_pres.pdf")
%   recolor_fig("lift.fig", "List", true)     % only print the legend entries
%
% Name-value options
%   "Palette" - N x 2 string [name, hex], default presentation_colors()
%   "Save"    - .fig path to save the recoloured figure ("" = don't)
%   "Export"  - image path for exportgraphics, vector content (.pdf, .svg,
%               .eps, .emf) or raster (.png, ...) ("" = don't)
%   "List"    - true: print each curve's legend entry (as matched against
%               the palette) and change nothing
%
% How curves are found: each line with a legend entry has its entry turned
% back into the variable name phaseAvg_UI shows ($u\,w$ -> u*w, $x\,
% \omega_y$ (tilt) -> x*w_y (tilt), "\&" -> "&", " (N wingbeats)" dropped)
% and looked up in the palette (see presentation_colors for the matching
% rule). Its old colour then identifies the rest of the curve:
%   - SD bands (patches tagged "std_band") whose colour is the GUI's
%     lighter version of it, 0.3*c + 0.7*white (draw_std_band /
%     get_light_color)
%   - lines with no legend entry in that colour ("force: inst" wingbeats,
%     drawn 1 - 0.6*(1 - c), keep that lightening)
% Marker faces filled with the old colour follow too. Line styles, widths
% and markers are kept. Curves with no palette entry are listed and left
% unchanged.

p = inputParser;
addParameter(p, "Palette", presentation_colors());
addParameter(p, "Save", "");
addParameter(p, "Export", "");
addParameter(p, "List", false);
parse(p, varargin{:});
opt = p.Results;

if nargin < 1 || isempty(src)
    fig = gcf;
elseif isgraphics(src, "figure")
    fig = src;
else
    fig = openfig(char(src), "new", "visible");
end

palette = string(opt.Palette);
keys = palette(:, 1);
cols = zeros(numel(keys), 3);
for k = 1:numel(keys)
    cols(k, :) = hex_to_rgb(palette(k, 2));
end

FADE_BAND = 0.7;   % draw_std_band / get_light_color in phaseAvg_UI
FADE_INST = 0.6;   % plot_inst_data in phaseAvg_UI
light = @(c, f) (1 - f) * c + f;
same = @(a, b) all(abs(a - b) <= 1.5/255);

[lines, patches] = collect_objects(fig);
shown = lines(arrayfun(@(h) h.HandleVisibility == "on" && ...
    strlength(string(h.DisplayName)) > 0, lines));

% ---- legend entry -> new colour, per visible line ----
old_c = zeros(0, 3);  new_c = zeros(0, 3);  ax_of = gobjects(0);
unmatched = strings(0);
for i = 1:numel(shown)
    h = shown(i);
    entry = string(h.DisplayName);
    is_inst = ~isempty(regexp(entry, '\(\d+ wingbeats\)\s*$', 'once'));
    name = normalize_entry(entry);
    if opt.List
        fprintf("%-40s <- %s\n", name, entry);
        continue
    end
    k = find(keys == name | endsWith(name, " - " + keys), 1);
    if isempty(k)
        unmatched(end+1) = name; %#ok<AGROW>
        continue
    end
    c_new = cols(k, :);
    if is_inst
        c_new = light(c_new, FADE_INST);
    end
    old_c(end+1, :) = h.Color; %#ok<AGROW>
    new_c(end+1, :) = c_new; %#ok<AGROW>
    ax_of(end+1) = axes_of(h); %#ok<AGROW>
end
if opt.List
    return
end

% two curves of one old colour in one axes but different new colours: their
% bands / hidden lines can't be told apart (first one wins)
for i = 1:size(old_c, 1)
    for j = i+1:size(old_c, 1)
        if ax_of(i) == ax_of(j) && same(old_c(i, :), old_c(j, :)) && ~same(new_c(i, :), new_c(j, :))
            warning("recolor_fig:ambiguous", ...
                "Two curves share a colour but get different new ones; their bands follow the first.");
        end
    end
end

% ---- recolour, matching by old colour within the same axes ----
% (all matches are found before anything is changed, so a new colour that
% equals another curve's old one can't be picked up twice)
targets = cell(size(old_c, 1), 1);
for i = 1:size(old_c, 1)
    ax = ax_of(i);
    in_ax = @(h) axes_of(h) == ax;
    L = lines(arrayfun(@(h) in_ax(h) && same(h.Color, old_c(i, :)), lines));
    P = patches(arrayfun(@(h) in_ax(h) && isnumeric(h.FaceColor) && ...
        same(h.FaceColor, light(old_c(i, :), FADE_BAND)), patches));
    targets{i} = {L, P};
end
for i = 1:size(old_c, 1)
    L = targets{i}{1};  P = targets{i}{2};
    for h = L(:)'
        if isnumeric(h.MarkerFaceColor) && same(h.MarkerFaceColor, h.Color)
            h.MarkerFaceColor = new_c(i, :);
        end
        h.Color = new_c(i, :);
    end
    for h = P(:)'
        h.FaceColor = light(new_c(i, :), FADE_BAND);
    end
end

if ~isempty(unmatched)
    fprintf("No palette colour for (left unchanged):\n");
    fprintf("    %s\n", unique(unmatched));
    fprintf("Add these names to presentation_colors to colour them.\n");
end

if strlength(string(opt.Save)) > 0
    savefig(fig, char(opt.Save));
end
if strlength(string(opt.Export)) > 0
    [~, ~, ext] = fileparts(char(opt.Export));
    if ismember(lower(ext), {'.pdf', '.svg', '.eps', '.emf'})
        exportgraphics(fig, char(opt.Export), "ContentType", "vector");
    else
        exportgraphics(fig, char(opt.Export), "Resolution", 300);
    end
end
end

% Every line and SD band of the figure's axes, hidden handles included
% (allchild: the "force: inst" wingbeat lines have HandleVisibility off),
% from both sides of a yyaxis plot (only the active side's objects are the
% axes' children)
function [lines, patches] = collect_objects(fig)
lines = gobjects(0);  patches = gobjects(0);
for ax = findall(fig, "Type", "axes")'
    two_sides = numel(ax.YAxis) > 1;
    if two_sides
        active = ax.YAxisLocation;
        sides = ["left", "right"];
    else
        sides = "";
    end
    for side = sides
        if two_sides, yyaxis(ax, side); end
        kids = allchild(ax);
        lines = [lines; kids(isgraphics(kids, "line"))]; %#ok<AGROW>
        P = kids(isgraphics(kids, "patch"));
        patches = [patches; P(string(get(P, "Tag")) == "std_band")]; %#ok<AGROW>
    end
    if two_sides, yyaxis(ax, active); end
end
end

function ax = axes_of(h)
ax = ancestor(h, "axes");
end

% Legend entry (LaTeX) -> the variable name the GUI shows:
%   "$x\,\omega_y$ (tilt)" -> "x*w_y (tilt)", "BA: $u\,w$" -> "BA: u*w",
%   "$\omega_x$ \& $\omega_y$" -> "w_x & w_y", "... (12 wingbeats)" -> "..."
function name = normalize_entry(entry)
name = string(entry);
name = regexprep(name, '\s*\(\d+ wingbeats\)\s*$', '');
name = erase(name, "$");
name = strrep(name, "\,", "*");
name = regexprep(name, '\\omega_\{?([xyz])\}?', 'w_$1');
name = regexprep(name, '\\([_%#&{}$])', '$1'); % \_ -> _, \& -> &
name = regexprep(name, '\s+', ' ');
name = strtrim(name);
end

function rgb = hex_to_rgb(hex)
hex = char(erase(string(hex), "#"));
rgb = [hex2dec(hex(1:2)), hex2dec(hex(3:4)), hex2dec(hex(5:6))] / 255;
end
