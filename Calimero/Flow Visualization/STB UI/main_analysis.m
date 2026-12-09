close all force
clear
clear phaseAvg_UI

% Change current working directory to the directory where this file is
cd(fileparts(mfilename('fullpath')));
addpath(genpath('../../'))
% readimx path (as main_processing). Added at the end so functions in this
% repo win over any older copies in Documents\MATLAB.
addpath(genpath('C:\Users\rgissler\Documents\MATLAB'), '-end')
check_path_duplicates() % warn if a function name is on the path more than once

% Data should be moved locally. Using this GUI with data stored on the LRS
% is slow
% One data root, or several as a string array: cases from all of them are
% listed together (a case in more than one root comes from the first).
% STB Round 1 holds the old flapper (February 2026) data; what differs for
% those cases is in helper functions\old_flapper_compat.m
% data_file_path = "W:\STB Round 1\";
% data_file_path = "C:\Users\rgissler\Documents\STB Processed Results\";
data_file_path = ["C:\Users\rgissler\Documents\STB Processed Results\", "W:\STB Round 1\"];
% data_file_path = "R:\ENG_Breuer_Shared\group\Wind turbine\Turbine_STB\Turbine_STB_02_17_2026\Processed Data\";

% GUI for plotting vector fields and wake topology
% a = flowField_UI(data_file_path);
% a.dynamic_plotting();

% Explainer movie of how the "phase avg: 3D plot" is built (one case,
% run on its own; 'preview', true for a quick low-res check)
make_wake_topology_movie("C:\Users\rgissler\Documents\STB Processed Results\", ...
    "x3_wings_20deg_6Hz_hr",'preview',true)
% make_wake_topology_movie("C:\Users\rgissler\Documents\STB Processed Results\", ...
%     "x3_wings_20deg_6Hz_hr")
% Same, as one clip per slide (GIF loops + an MP4 of the turn and build)
% make_wake_topology_movie("C:\Users\rgissler\Documents\STB Processed Results\", ...
%     "x3_wings_20deg_6Hz_hr", 'mode', "clips")

% GUI for plotting instantaneous vector fields before phase averaging
% b = flowFieldInst_UI(data_file_path);
% b.dynamic_plotting();

% GUI for plotting phase averaged quantities
% c = phaseAvg_UI(data_file_path);
% c.dynamic_plotting();

% % GUI for plotting time averaged quantities
% d = timeAvg_UI(data_file_path);
% d.dynamic_plotting();

% ----------------------------------------------
% Diagnostic recommendations from Claude

% case_name = "x3_wings_20deg_6Hz";
% file = stb_file_paths(processed_results_dir(data_file_path), case_name, "", "bin");   % or "particle_pool_hr20"
% o.taper = 0.75;   % taper width in chords
% B = wake_lift_budget(file, case_name, default_trim_bounds(), o);

% M = slab_derivative_map(file);

% T = mean_weighting_check(data_file_path, "x3_wings_20deg");