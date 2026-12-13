function outFile = exportFigVector(fig, outFile, opts)
%EXPORTFIGVECTOR Export a 2D MATLAB figure as vector graphics (PDF, SVG or EPS)
%for editing in Illustrator, at a fixed size.
%
%   exportFigVector()                          exports gcf, asks where to save
%   exportFigVector(fig)                       exports fig, asks where to save
%   exportFigVector(fig, 'name.pdf')           figure sized to 800 x 600
%   exportFigVector(fig, 'name.svg')           format follows the extension
%   exportFigVector(fig, 'name', 'Format', 'svg')
%   exportFigVector(fig, 'name.pdf', 'Size', [1200 800])
%   exportFigVector(fig, 'Preview', true)      only resize the figure, no export
%
%   Companion to exportFigPNG: same Size / Preview behaviour, so a figure
%   exported with both functions has the same layout. Every line, patch,
%   text label and the legend is a separate editable object in the output,
%   so you can export the full figure once and delete curves in
%   Illustrator to make build-up versions for a slide, with the axes,
%   labels and legend staying exactly where they are.
%
%   Formats
%     pdf (default)  exportgraphics, vector content. Keeps the transparency
%                    of shaded bands (FaceAlpha). Opens directly in
%                    Illustrator; recommended.
%     svg            print -dsvg -vector. Also keeps transparency.
%     eps            exportgraphics, vector content. EPS has no
%                    transparency, so translucent bands come out opaque or
%                    are rasterized - avoid for figures with shaded bands.
%
%   The output is cropped tightly to the plotted content, like
%   exportFigPNG. Text stays as live text where MATLAB allows it (labels
%   using the LaTeX interpreter may come out as outlined shapes).

    arguments
        fig = gcf
        outFile {mustBeTextScalar} = ''
        opts.Size (1,2) double {mustBePositive} = [800 600]   % [width height], MATLAB position pixels
        opts.Format {mustBeTextScalar} = ''                  % 'pdf', 'svg' or 'eps'; default from extension, else pdf
        opts.Preview (1,1) logical = false
    end

    % Resize the open figure to the export size and leave it that way
    resizeFigure(fig, opts.Size);

    if opts.Preview
        fprintf('Figure resized to %d x %d (preview only, nothing saved)\n', opts.Size);
        outFile = '';
        return
    end

    % Ask for a file name if none was given
    if strlength(outFile) == 0
        [f, p, idx] = uiputfile({'*.pdf', 'PDF (recommended)'; ...
                                 '*.svg', 'SVG'; ...
                                 '*.eps', 'EPS (no transparency)'}, ...
                                'Save figure as vector graphics', 'figure.pdf');
        if isequal(f, 0)
            outFile = '';
            disp('Export cancelled (figure was still resized).');
            return
        end
        outFile = fullfile(p, f);
        if strlength(opts.Format) == 0
            fmts = ["pdf" "svg" "eps"];
            [~, ~, e] = fileparts(f);
            if isempty(e), opts.Format = fmts(idx); end
        end
    end

    % Work out the format: explicit option, then extension, then pdf
    [p, n, e] = fileparts(char(outFile));
    fmt = lower(string(opts.Format));
    if strlength(fmt) == 0
        fmt = lower(string(erase(e, '.')));
        if ~ismember(fmt, ["pdf" "svg" "eps"]), fmt = "pdf"; end
    end
    if ~ismember(fmt, ["pdf" "svg" "eps"])
        error('exportFigVector:format', 'Format must be pdf, svg or eps, not "%s".', fmt);
    end
    outFile = fullfile(p, [n '.' char(fmt)]);

    switch fmt
        case {"pdf", "eps"}
            % exportgraphics crops tightly around the plotted content
            exportgraphics(fig, outFile, ...
                'ContentType', 'vector', ...
                'BackgroundColor', 'none');
        case "svg"
            % print saves the whole figure, so crop the paper to the figure
            % and force the vector renderer (otherwise MATLAB may embed a
            % bitmap for figures with transparency)
            oldPaper = {fig.PaperPositionMode, fig.InvertHardcopy};
            fig.PaperPositionMode = 'auto';
            fig.InvertHardcopy = 'off';
            c = onCleanup(@() set(fig, 'PaperPositionMode', oldPaper{1}, ...
                                       'InvertHardcopy',    oldPaper{2}));
            print(fig, outFile, '-dsvg', '-vector');
    end

    if strcmp(fmt, "eps") && hasTransparency(fig)
        warning('exportFigVector:transparency', ...
            ['The figure has translucent objects (e.g. shaded bands). EPS cannot ' ...
             'store transparency; use PDF or SVG to keep them translucent.']);
    end

    fprintf('Saved %s (figure %d x %d, vector %s)\n', ...
        outFile, opts.Size(1), opts.Size(2), upper(fmt));
end

function tf = hasTransparency(fig)
    objs = findall(fig, '-property', 'FaceAlpha');
    tf = false;
    for k = 1:numel(objs)
        a = objs(k).FaceAlpha;
        if isnumeric(a) && a < 1, tf = true; return; end
    end
end

function resizeFigure(fig, sz)
    if strcmp(fig.WindowStyle, 'docked')
        fig.WindowStyle = 'normal';   % docked figures can't be resized
        drawnow;
    end
    oldUnits = fig.Units;
    fig.Units = 'pixels';
    pos = fig.Position;
    top = pos(2) + pos(4);                      % keep the top-left corner fixed
    fig.Position = [pos(1), top - sz(2), sz(1), sz(2)];
    fig.Units = oldUnits;
    drawnow;
end
