% "< handle" used to pass by reference instead of a copy. I did
% this on 10/10/24 after having some issue with the file save
% functionality. The property was update in obj.update_plot but
% not in the callback function. I guess I always thought it was
% pass by reference, but default is to pass a copy
classdef phaseAvg_UI < handle

    properties (Constant)
        COLOR_ACTIVE = [0.3010 0.7450 0.9330];
        COLOR_INACTIVE = [1 1 1];

        OLD_FLAPPER_SOURCE_MODE = "old flapper";
        NEW_FLAPPER_SOURCE_MODE = "new flapper";
        DEFAULT_VERSION_LABEL = "default";
        DIST_COMP_PLACEHOLDER = "Select case (Distance Comp)";
        % particle-track method the HRPP button selects (particle pool fit
        % with harmonic regression, as in timeAvg_UI / flowField_UI)
        HRPP_METHOD = "particle_pool_hr20";
        % Harmonic regression (HR) cases: force curves computed from the
        % fitted fields that get the +/- 1 SD band of their BA version
        % (scatter of the per-frame force about its fit). Only forces
        % linear in the field: for those the integral of the fitted field
        % is the fit of the per-frame integral, so the two share their
        % scatter. Products of velocities (lift.vel_diff, lift_vel,
        % drag_vel, Bernoulli) are left out; their BA versions have bands.
        % force curves whose band is the per-frame scatter of their BA
        % version (u*w = lift_vel, (u-U)*u = drag_vel included)
        HR_BAND_FORCE_NAMES = ["lift.vortX", "drag.tot", "drag.vortY", "drag.vortZ", "lift_vel", "drag_vel"];
        NUM_VARS = 4; % variables plotted at once (Variables panel)
        CASE_LINE_STYLES = ["-", "--", ":", "-."]; % per case, when cases and variables both vary
        % points per wingbeat the "force: inst" fits are drawn with
        INST_EVAL_POINTS = 200;
        cur_types = ["flexible";"UP_one_flexible";"UP_two_flexible"];
        downstream_distance_labels = ["x = 0.9m"; "x = 1.3m"; "x = 1.7m"];
        new_flapper_downstream_types = ["x1";"x2";"x3";"x4";"x5";"MPS"];
        new_flapper_distance_labels = ["x1";"x2";"x3";"x4";"x5";"MPS"];

        % Streamwise separation (m) between the robot and the imaging
        % plane, used for the convection phase shift. Entries line up
        % with cur_types / new_flapper_downstream_types. Set an entry to
        % NaN if unknown (no shift applied). Set in plane_downstream_dists
        % (shared with timeAvg_UI and flowField_UI).
        downstream_dists = plane_downstream_dists("old"); % flexible, UP_one, UP_two
        new_flapper_downstream_dists = plane_downstream_dists("new"); % x1-x5, MPS
        conv_speed = plane_downstream_dists("conv_speed"); % m/s, convection speed of the wake
    end

properties

    root_path; % file path to data (the primary data root)
    PIV_path;
    force_path;
    % All data roots (e.g. ["C:\...\STB Processed Results\", "W:\STB Round 1\"]) and, for each
    % wing type, the root its STB cases came from (its load cell data is
    % read from that root's Force Measurements)
    data_roots;
    type_root_map;
    phase_case_map;   % selection label -> case files (stb_file_paths struct)

    inds;

    active_types;
    active_names;
    active_labels;

    % "w_x & w_y": lift fitted through y*w_x (value) and the per-bin w_y
    % rate (time derivative) together (get_vortXY_lift, lift_vort_fit)
    force_var_types = ["y*w_x", "x*w_y", "w_x & w_y", "(u-U)*w", "u*w",...
        "Drag - Vorticity", "z*w_y", "y*w_z", "(u-U)*u",...
        "y*w_x (u avg)", "Drag - Vorticity (u avg)",... % (u avg): vorticity of the phase-averaged velocity
        "x*w_y (edge)", "y*w_x (taper)",... % omega_y lift with the tapered edge terms / omega_x lift with the same edge taper (get_wake_lift)
        "u*w (extrap)", "(u-U)*u (extrap)",... % velocity-only forces on the Helmholtz-extrapolated field
        "u*w (extrap fill)", "(u-U)*u (extrap fill)",... % same, measured velocity inside the FOV, extrapolated outside
        "x*w_y (frozen)", "x*w_y (edge, frozen)",... % frozen flow: omega_y, omega_z with d/dx = (1/U) d/dt instead of the slab derivative
        "Drag - Vorticity (frozen)", "z*w_y (frozen)", "y*w_z (frozen)",...
        "x*w_y (tilt)"]; % omega_y lift from the x vorticity equation: rate int (u*w_y - v*w_x) dA, no frozen flow (get_wake_lift)
    flow_var_types = ["u", "v", "w", "wx", "wy", "wz", "hel", "wx - z", "wx - y", ...
                "wx - stretch", "wx - y-tilt", "wx - z-tilt", ...
                "wy - x-tilt", "wy - stretch", "wy - z-tilt", ...
                "wz - x-tilt", "wz - y-tilt", "wz - stretch", ...
                "y * wx - stretch", "y * wx - y-tilt", "y * wx - z-tilt", ...
                "u'u'","v'v'","w'w'","u'v'","u'w'","v'w'", "u'w_x'","u'w_y'",...
                "Q - z", "Q - y", "Qx - z", "Qx - y", "wx (u avg)", "wy (u avg)", "wz (u avg)",...
                "du/dx", "du/dy", "du/dz", "dv/dx", "dv/dy", "dv/dz", "dw/dx", "dw/dy", "dw/dz",...
                "du/dx (frozen)", "dv/dx (frozen)", "dw/dx (frozen)", "wy (frozen)", "wz (frozen)",...
                "div (slab)", "div (frozen)", "div rms (slab)", "div rms (frozen)"];
    kin_var_types = ["Speed", "Speed Error", "Acceleration",...
                "Wing Position", "Wing Speed", "Wing Acceleration",...
                "Voltage", "Modeled Voltage", "Current", "Power"];

    force_var_names = ["lift.vortX", "lift.vortY", "lift.vortXY", "lift.vel_diff", "lift_vel",...
                    "drag.tot", "drag.vortY", "drag.vortZ", "drag_vel",...
                    "lift_uavg.vortX", "drag_uavg.tot",...
                    "lift.vortY_edge", "lift.vortX_taper",...
                    "lift_vel_B", "drag_vel_B", "lift_vel_B_fill", "drag_vel_B_fill",...
                    "lift_ff.vortY", "lift_ff.vortY_edge",...
                    "drag_ff.tot", "drag_ff.vortY", "drag_ff.vortZ",...
                    "lift.vortY_tilt"];
    % forces that are only stored (_integral file, from the Helmholtz
    % extrapolation in processing), never calculated live. Time averages
    % processed after the extrapolation was added for them have these
    % too, so PIV Body Sub can subtract them
    stored_only_force_names = ["lift_vel_B", "drag_vel_B", "lift_vel_B_fill", "drag_vel_B_fill"];
    flow_var_names = ["u_avg", "v_avg", "w_avg",...
                    "vortX_avg", "vortY_avg","vortZ_avg", "hel_avg",...
                    "wx_z", "wx_y","wx_stretch","wx_tilt_y","wx_tilt_z",...
                    "wy_tilt_x","wy_stretch","wy_tilt_z",...
                    "wz_tilt_x","wz_tilt_y","wz_stretch",...
                    "wx_stretch_ymom","wx_tilt_y_ymom","wx_tilt_z_ymom",...
                    "uu_avg","vv_avg","ww_avg","uv_avg","uw_avg","vw_avg",...
                    "uwx_avg","uwy_avg",...
                    "Qx_z", "Qx_y",...
                    "Qxcomp_z", "Qxcomp_y",... % Q_x (not Q) centroid
                    "vortX_uavg_avg", "vortY_uavg_avg", "vortZ_uavg_avg",...
                    "dudx_avg", "dudy_avg", "dudz_avg", "dvdx_avg", "dvdy_avg", "dvdz_avg", "dwdx_avg", "dwdy_avg", "dwdz_avg",...
                    "dudx_ff_avg", "dvdx_ff_avg", "dwdx_ff_avg", "vortY_ff_avg", "vortZ_ff_avg",...
                    "div_slab_avg", "div_ff_avg", "div_slab_rms", "div_ff_rms"];
    kin_var_names = ["phase_avg_speed", "phase_avg_speed_error",...
                         "phase_avg_acc", "phase_avg_wing_pos",...
                         "phase_avg_wing_speed", "phase_avg_wing_acc",...
                         "phase_avg_volt", "phase_avg_volt_model", "phase_avg_cur", "phase_avg_power"];

    force_y_labels = ["Lift (N)","Lift (N)","Lift (N)","Lift (N)","Lift (N)",...
        "Drag (N)", "Drag (N)", "Drag (N)", "Drag (N)",...
        "Lift (N)", "Drag (N)",...
        "Lift (N)", "Lift (N)",...
        "Lift (N)", "Drag (N)", "Lift (N)", "Drag (N)",...
        "Lift (N)", "Lift (N)",...
        "Drag (N)", "Drag (N)", "Drag (N)",...
        "Lift (N)"];
    flow_y_labels = ["$\overline{u} \; / \; U$", "$\overline{v} \; / \; U$",...
                    "$\overline{w} \; / \; U$", "\boldmath$\frac{\omega_x c}{U_{\infty}}$",...
                    "\boldmath$\frac{\omega_y c}{U_{\infty}}$", "\boldmath$\frac{\omega_z c}{U_{\infty}}$",...
                    "helicity", "z/L", "y/L", ...
                    "$\omega_x \frac{\partial u}{\partial x}$",...
                    "$\omega_y \frac{\partial u}{\partial y}$",...
                    "$\omega_z \frac{\partial u}{\partial z}$",...
                    "$\omega_x \frac{\partial v}{\partial x}$",...
                    "$\omega_y \frac{\partial v}{\partial y}$",...
                    "$\omega_z \frac{\partial v}{\partial z}$",...
                    "$\omega_x \frac{\partial w}{\partial x}$",...
                    "$\omega_y \frac{\partial w}{\partial y}$",...
                    "$\omega_z \frac{\partial w}{\partial z}$",...
                    "$\int y \, \omega_x \frac{\partial u}{\partial x} \, dA$",...
                    "$\int y \, \omega_y \frac{\partial u}{\partial y} \, dA$",...
                    "$\int y \, \omega_z \frac{\partial u}{\partial z} \, dA$",...
                    "$\overline{u'u'} \; / \; U^2$",...
                    "$\overline{v'v'} \; / \; U^2$",...
                    "$\overline{w'w'} \; / \; U^2$",...
                    "$\overline{u'v'} \; / \; U^2$",...
                    "$\overline{u'w'} \; / \; U^2$",...
                    "$\overline{v'w'} \; / \; U^2$",...
                    "$\overline{u'\omega_x'} \; \frac{c}{U_{\infty}^2}$",...
                    "$\overline{u'\omega_y'} \; \frac{c}{U_{\infty}^2}$",...
                    "Q centroid $z/L$", "Q centroid $y/L$",...
                    "$Q_x$ centroid $z/L$", "$Q_x$ centroid $y/L$",...
                    "\boldmath$\frac{\omega_x c}{U_{\infty}}$ (u avg)",...
                    "\boldmath$\frac{\omega_y c}{U_{\infty}}$ (u avg)",...
                    "\boldmath$\frac{\omega_z c}{U_{\infty}}$ (u avg)",...
                    "$\overline{\partial u / \partial x} \; c / U$",...
                    "$\overline{\partial u / \partial y} \; c / U$",...
                    "$\overline{\partial u / \partial z} \; c / U$",...
                    "$\overline{\partial v / \partial x} \; c / U$",...
                    "$\overline{\partial v / \partial y} \; c / U$",...
                    "$\overline{\partial v / \partial z} \; c / U$",...
                    "$\overline{\partial w / \partial x} \; c / U$",...
                    "$\overline{\partial w / \partial y} \; c / U$",...
                    "$\overline{\partial w / \partial z} \; c / U$",...
                    "$\overline{\partial u / \partial x} \; c / U$ (frozen)",...
                    "$\overline{\partial v / \partial x} \; c / U$ (frozen)",...
                    "$\overline{\partial w / \partial x} \; c / U$ (frozen)",...
                    "\boldmath$\frac{\omega_y c}{U_{\infty}}$ (frozen)",...
                    "\boldmath$\frac{\omega_z c}{U_{\infty}}$ (frozen)",...
                    "$\overline{\nabla \cdot \mathbf{u}} \; c / U$ (slab $\partial u / \partial x$)",...
                    "$\overline{\nabla \cdot \mathbf{u}} \; c / U$ (frozen $\partial u / \partial x$)",...
                    "$\mathrm{rms}(\nabla \cdot \mathbf{u}) \; c / U$ (slab $\partial u / \partial x$)",...
                    "$\mathrm{rms}(\nabla \cdot \mathbf{u}) \; c / U$ (frozen $\partial u / \partial x$)"];
    kin_y_labels = ["Speed (Hz)", "Speed Error (Hz)", "Acceleration (Hz^2)", ...
        "Position (rad)", "Speed (rad/s)", "Acceleration (rad/s^2)",...
        "Voltage (V)", "Voltage (V)", "Current (mA)", "Power (mW)"];

    % Load cell variables: wingbeat-averaged load cell data (the Force Data
    % filter in the Load Cell panel), measured at the robot. Names start
    % with "LC_" (same as timeAvg_UI).
    lc_var_types = ["drag (LC)", "lift (LC)", "pitch (LC)",...
        "voltage (LC)", "current (LC)", "electric power (LC)"];
    lc_var_names = ["LC_drag", "LC_lift", "LC_pitch", "LC_volt", "LC_cur", "LC_power"];
    lc_y_labels = ["Drag (N)", "Lift (N)", "Pitch Moment (N m)",...
        "Voltage (V)", "Current (mA)", "Power (mW)"];

    % Time-resolved lift ("force: inst"): one curve per fully resolved
    % wingbeat, fitted through that wingbeat's frames (per-frame lift
    % saved by inst_lift_case / main_inst_lift as lift_frames), not
    % averaged. y*w_x: values alone, x*w_y: w_y rate (derivative) alone,
    % w_x & w_y: both (inst_lift_wingbeats, lift_vort_fit). Listed under
    % these names in the dropdown; the "inst: " prefix only keeps the
    % internal type names unique.
    % x*w_y (tilt): the tilting w_y rate (lift_frames.vortY_tilt_rate) alone
    inst_var_types = ["y*w_x", "x*w_y", "w_x & w_y", "x*w_y (tilt)"];
    inst_var_names = ["inst_lift.vortX", "inst_lift.vortY", "inst_lift.vortXY", "inst_lift.vortY_tilt"];
    inst_y_labels = ["Lift (N)", "Lift (N)", "Lift (N)", "Lift (N)"];
    % harmonics of the lift fits (w_x & w_y phase average and all "force:
    % inst" curves); lowered per wingbeat where its frames can't resolve
    % them (Fit H in the Variables panel)
    lift_fit_H;
    % variable type currently selected in the Variables panel
    var_type;
    % cases whose "force: inst" diagnostics were printed this plot
    inst_diag_printed = strings(0);

    % "fc = 10*fw + notch": the fc = 10*fw data with the wing resonance
    % band(s) removed (filtered_data_notch in process_trial; only in files
    % processed since it was added, older files print "not saved")
    load_cell_types = ["no filter", "fc = 10*fw", "fc = 5*fw", "fc = 2*fw",...
                     "fc = 10*fw + notch"];
    load_cell_names = ["wingbeat_avg_forces_raw",...
                     "wingbeat_avg_forces",...
                     "wingbeat_avg_forces_smoother",...
                     "wingbeat_avg_forces_smoothest",...
                     "wingbeat_avg_forces_notch"];
    load_cell_dict;


    % Normalize Y-axis: forces as coefficients F / (1/2 rho U_inf^2 S),
    % moments / (1/2 rho U_inf^2 S c) (get_y_norm_factor); other
    % variables unchanged
    y_norm;
    % Normalize X-axis: time over the wingbeat period (t/T) when on, time
    % in seconds (t/T times each case's measured period) when off
    x_norm;
    % wingbeat periods (s) of the cases plotted in this update (x_norm
    % off), for the x-axis limits and the stroke labels
    plot_periods = [];
    % boolean, move pitch moment from center of transducer to LE
    pitch_shift;
    % boolean, subtraction on or off
    PIV_sub;
    % which steady case to subtract: "ring", "body", "gliding" or "freestream"
    PIV_sub_case;
    force_sub;
    % boolean, shade +/- 1 standard deviation around the curves that have
    % one: load cell (wingbeat-to-wingbeat, wingbeat_std_forces*) and BA
    % PIV forces (frame-to-frame within each bin, *_before_std)
    std_band;
    % band of HRPP (particle harmonic regression) curves:
    %   "frame_sd"  per-frame scatter of the same case's HR / binned forces
    %               (as the binned and HR bands), curve SE where there is none
    %   "se_resid"  95% band of the curve, noise from the curve's residuals
    %               (<name>_hr_se, hr_curve_uncertainty)
    %   "se_frames" 95% band of the curve, noise from the binned per-frame
    %               scatter (<name>_hr_se_frames, hr_curve_uncertainty_frames;
    %               also gives lift.vortY from the per-frame omega_y rate)
    hrpp_err_method;
    RPCA;
    HR;    % harmonic regression files (_hr, from bools.harmonic_reg)
    HRPP;  % particle pool + harmonic regression files (_<HRPP_METHOD>); not combined with HR / RPCA
    load_cell_force_var;
    % boolean, spectrum plot overrides phase averaged plot
    spectrum;
    % boolean, scale frequencies of spectrum by wingbeat freq
    freq_scale;
    % boolean, log scale frequencies of spectrum when plotting
    log_scale;
    % 1, 2, or 3.
    % 1 - Raw, no filter
    % 2 - Filtered - 50 Hz cutoff frequency
    % 3 - Filtered - 10*wingbeat frequency cutoff frequency
    filt_num;
    saveFig;

    calc_bool;
    % boolean, phase shift PIV force curves by the time the wake takes
    % to convect from the robot to the imaging plane
    conv_shift;
    % boolean, mark stroke reversals and shade the downstroke (only
    % available with conv_shift, since only then are all curves in the
    % robot's wing phase)
    label_stroke;
    % boolean, draw markers on the curves ("Markers On"); off: lines only
    markers_on;
    % with conv_shift, order of the strokes across the plotted wingbeat
    % (dropdown next to Convection Shift, see get_stroke_shift_frac):
    % "UDU" downstroke centred (no extra shift), "DUD" upstroke centred,
    % "DU" starts at the top of the stroke (downstroke then upstroke),
    % "UD" starts at the bottom (upstroke then downstroke)
    stroke_order;
    align_bool;
    % boolean, with align_bool: plot the cross-correlations used for the
    % alignment instead of the aligned curves
    corr_bool;
    separate_y_axis_bool;
    mean_subtraction_bool;
    % used to calculate forces from vector field data

    % ------- Available parameters user can select from -------
    available_selections;
    source_mode;
    source_modes;

    selection; % list of selected cases
    sel_type;
    sel_freq;
    sel_amp;
    sel_version;

    % Curves currently displayed on plot
    plot_curves;

    % boolean, Distance Comp on (dropdown of amplitude / frequency cases
    % that fills the case list with every downstream position)
    dist_comp;
    % Strouhal number of each Distance Comp case, cached as it loads
    % files: "<source mode>|<amp>deg_<freq>Hz" -> St
    dist_comp_st_cache;

    distance_labels;
    distance_type_dict;
    type_distance_dict
end

methods
    % Constructor Function
    % Defines constants and default values for parameters
    function obj = phaseAvg_UI(data_path)
        % data_path: one data root, or several as a string array (e.g. the
        % new flapper data and the old flapper STB Round 1 folder)
        obj.data_roots = string(data_path(:))';
        obj.root_path = obj.data_roots(1);
        obj.PIV_path = processed_results_dir(obj.root_path);
        obj.force_path = force_measurements_dir(obj.root_path);

        obj.inds = [];
        obj.lift_fit_H = 10;
        obj.var_type = "kinematics";
        [obj.active_types, obj.active_names, obj.active_labels] = obj.get_all_variable_options();
        % bj.force_var_types = ["Lift - Vorticity", "y*\omega_x", "x*\omega_y", "u*w", "BA: y*\omega_x",...
        %     "Drag - Vorticity", "z*\omega_y", "y*\omega_z", "(u-U)*u", "BA: (u-U)*u"];
        % obj.force_var_names = ["lift.tot", "lift.vortX", "lift.vortY", "lift_vel", "lift_before_avg.vortX",...
        %             "drag.tot", "drag.vortY", "drag.vortZ", "drag_vel", "drag_before_avg"];

        obj.y_norm = false;
        obj.x_norm = true;
        obj.PIV_sub = false;
        obj.PIV_sub_case = "ring";
        obj.force_sub = false;
        obj.std_band = true;
        obj.hrpp_err_method = "frame_sd";
        obj.RPCA = false;
        obj.HR = false;
        obj.HRPP = false;
        obj.load_cell_force_var = "wingbeat_avg_forces_smoothest";
        obj.freq_scale = false;
        obj.log_scale = false;
        obj.filt_num = 3;
        obj.saveFig = false;

        obj.calc_bool = false;
        obj.conv_shift = false;
        obj.stroke_order = "UDU";
        obj.label_stroke = false;
        obj.markers_on = true;
        obj.align_bool = false;
        obj.corr_bool = false;
        obj.separate_y_axis_bool = false;
        obj.mean_subtraction_bool = false;
        obj.dist_comp = false;
        obj.dist_comp_st_cache = containers.Map('KeyType', 'char', 'ValueType', 'double');

        obj.load_cell_dict = containers.Map(cellstr(obj.load_cell_types), cellstr(obj.load_cell_names));

        % Search through files in path to get types and speeds

        % Get types, amplitudes, frequencies, and file versions from the
        % names of the phase averaged files in every data root
        obj.available_selections = cell(0, 4);
        obj.type_root_map = containers.Map('KeyType', 'char', 'ValueType', 'char');
        obj.phase_case_map = containers.Map('KeyType', 'char', 'ValueType', 'any');
        for r = 1:numel(obj.data_roots)
            % one case per <stem>_<method>_fields.mat (+ _shared, _integral);
            % the first root holding a label wins
            cases = stb_list_phase_avg(processed_results_dir(obj.data_roots(r)) + "phase_avg\");
            for k = 1:numel(cases)
                if ~isKey(obj.phase_case_map, char(cases(k).label))
                    obj.phase_case_map(char(cases(k).label)) = cases(k).files;
                end
            end
            root_selections = obj.get_phase_avg_selections_from_labels(string({cases.label}));
            for k = 1:size(root_selections, 1)
                key = char(string(root_selections{k, 1}));
                if ~isKey(obj.type_root_map, key)
                    obj.type_root_map(key) = char(obj.data_roots(r));
                end
            end
            obj.available_selections = [obj.available_selections; root_selections];
        end

        if isempty(obj.available_selections)
            error("No STB files found in Processed Results\\phase_avg\\ of %s. Expected *_<method>_fields.mat files (new layout).", strjoin(obj.data_roots, ", "))
        end

        obj.source_modes = obj.get_available_source_modes();
        if isempty(obj.source_modes)
            error("No old or new flapper STB files found in %s.", strjoin(obj.data_roots, ", "))
        end
        obj.source_mode = obj.source_modes(1);

        obj.plot_curves = [];
        % attachFileListsToBird(path, cur_bird);

        obj.reset_type_options_for_source();
    end

    % Builds figure with all UI elements and defines all callback
    % functions to be used when user clicks on UI elements
    function dynamic_plotting(obj)
        % Create a GUI figure with a grid layout.  The option sidebar uses
        % layout managers so controls stay accessible as the window changes
        % size instead of relying on monitor-dependent pixel positions.
        [option_panel, plot_panel, ~] = setupFig();
        option_panel.AutoResizeChildren = true;
        if isprop(option_panel, "Scrollable")
            option_panel.Scrollable = "on";
        end

        sidebar_grid = uigridlayout(option_panel, [23, 1]);
        sidebar_grid.ColumnWidth = {'1x'};
        sidebar_grid.RowHeight = {30, 30, 30, 30, 30, 30, 30, 110, 30, 30, 30, 409, 30, 0, 30, 30, 30, 30, 30, 24, 30, 30, 30};
        sidebar_grid.Padding = [10 10 10 10];
        sidebar_grid.RowSpacing = 6;
        if isprop(sidebar_grid, "Scrollable")
            sidebar_grid.Scrollable = "on";
        end

        % Dropdown box for old/new flapper source selection
        source_dropdown = uidropdown(sidebar_grid);
        source_dropdown.Layout.Row = 1;
        source_dropdown.Layout.Column = 1;
        source_dropdown.Items = obj.source_modes;
        source_dropdown.Value = obj.source_mode;

        % Dropdown box for flapper type selection
        d1 = uidropdown(sidebar_grid);
        d1.Layout.Row = 2;
        d1.Layout.Column = 1;
        d1.Items = [obj.distance_labels(:); "all"];

        % Dropdown box for wingbeat frequency selection
        d2 = uidropdown(sidebar_grid);
        d2.Layout.Row = 3;
        d2.Layout.Column = 1;
        cur_freqs = obj.get_freq_options(obj.sel_type, obj.sel_amp);
        freqs_string = string(cur_freqs(:)) + " Hz";
        d2.Items = [freqs_string; "all"];

        % Dropdown box for wingbeat amplitude selection
        d3 = uidropdown(sidebar_grid);
        d3.Layout.Row = 4;
        d3.Layout.Column = 1;
        cur_amps = obj.get_amp_options(obj.sel_type, obj.sel_freq);
        d3.Items = [string(cur_amps(:)) + " deg"; "all"];

        % Dropdown box for file version selection
        d4 = uidropdown(sidebar_grid);
        d4.Layout.Row = 5;
        d4.Layout.Column = 1;
        obj.update_version_dropdown(d4);

        % (dist_comp_dropdown is made further down; source_change refreshes it)
        source_dropdown.ValueChangedFcn = @(src, event) source_change(src, event, d1, d2, d3, d4, plot_panel);
        d1.ValueChangedFcn = @(src, event) type_change(src, event, d2, d3, d4);
        d2.ValueChangedFcn = @(src, event) freq_change(src, event, d3, d4);
        d3.ValueChangedFcn = @(src, event) amp_change(src, event, d2, d4);
        d4.ValueChangedFcn = @(src, event) version_change(src, event);

        % RPCA, HR (harmonic regression) and HRPP (particle pool harmonic
        % regression) buttons share a row
        variant_grid = uigridlayout(sidebar_grid, [1, 3]);
        variant_grid.Layout.Row = 6;
        variant_grid.Layout.Column = 1;
        variant_grid.ColumnWidth = {'1x', '1x', '1x'};
        variant_grid.RowHeight = {'1x'};
        variant_grid.Padding = [0 0 0 0];
        variant_grid.ColumnSpacing = 8;

        rpca_button = uibutton(variant_grid, "state");
        rpca_button.Layout.Row = 1;
        rpca_button.Layout.Column = 1;
        rpca_button.Text = "RPCA";
        rpca_button.FontSize = 15;
        rpca_button.BackgroundColor = obj.get_button_color(obj.RPCA);
        rpca_button.ValueChangedFcn = @(src, event) RPCA_change(src, event);

        hr_button = uibutton(variant_grid, "state");
        hr_button.Layout.Row = 1;
        hr_button.Layout.Column = 2;
        hr_button.Text = "HR";
        hr_button.FontSize = 15;
        hr_button.Tooltip = "Harmonic regression files (_hr)";
        hr_button.BackgroundColor = obj.get_button_color(obj.HR);
        hr_button.ValueChangedFcn = @(src, event) HR_change(src, event);

        hrpp_button = uibutton(variant_grid, "state");
        hrpp_button.Layout.Row = 1;
        hrpp_button.Layout.Column = 3;
        hrpp_button.Text = "HRPP";
        hrpp_button.FontSize = 15;
        hrpp_button.Tooltip = "Particle pool harmonic regression files (_" + obj.HRPP_METHOD + ")";
        hrpp_button.BackgroundColor = obj.get_button_color(obj.HRPP);
        hrpp_button.ValueChangedFcn = @(src, event) HRPP_change(src, event);

        % Button to add entry defined by selected type,
        % frequency, angle, and speed to list of plotted cases
        entry_button_grid = uigridlayout(sidebar_grid, [1, 2]);
        entry_button_grid.Layout.Row = 7;
        entry_button_grid.Layout.Column = 1;
        entry_button_grid.ColumnWidth = {'1x', '1x'};
        entry_button_grid.RowHeight = {'1x'};
        entry_button_grid.Padding = [0 0 0 0];
        entry_button_grid.ColumnSpacing = 8;

        b2 = uibutton(entry_button_grid);
        b2.Layout.Row = 1;
        b2.Layout.Column = 1;
        b2.BackgroundColor = [1 1 1];
        b2.Text = "Add entry";

        % Button to remove entry defined by selected type,
        % frequency, angle, and speed from list of plotted cases
        b3 = uibutton(entry_button_grid);
        b3.Layout.Row = 1;
        b3.Layout.Column = 2;
        b3.BackgroundColor = [1 1 1];
        b3.Text = "Delete entry";

        % List of cases currently displayed on the plots
        lbox = uilistbox(sidebar_grid);
        lbox.Layout.Row = 8;
        lbox.Layout.Column = 1;
        lbox.Items = strings(0);

        b2.ButtonPushedFcn = @(src, event) addToList(src, event, plot_panel, lbox);
        b3.ButtonPushedFcn = @(src, event) removeFromList(src, event, plot_panel, lbox);

        b33 = uibutton(sidebar_grid);
        b33.Layout.Row = 9;
        b33.Layout.Column = 1;
        b33.Text = "Clear Entries";
        b33.FontSize = 18;
        b33.BackgroundColor = [1 1 1];
        b33.ButtonPushedFcn = @(src, event) clearList(src, event, plot_panel, lbox);

        % Distance Comp: when on, the dropdown below lists each
        % amplitude / frequency case (e.g. 20deg_2Hz), sorted by Strouhal
        % number; picking one fills the case list with that case at every
        % downstream position (x1, x2, ...)
        dist_comp_button = uibutton(sidebar_grid, "state");
        dist_comp_button.Layout.Row = 10;
        dist_comp_button.Layout.Column = 1;
        dist_comp_button.Text = "Distance Comp";
        dist_comp_button.FontSize = 15;
        dist_comp_button.Tooltip = "Compare one amplitude / frequency case across downstream positions";
        dist_comp_button.BackgroundColor = obj.get_button_color(false);

        dist_comp_dropdown = uidropdown(sidebar_grid);
        dist_comp_dropdown.Layout.Row = 11;
        dist_comp_dropdown.Layout.Column = 1;
        dist_comp_dropdown.Items = obj.DIST_COMP_PLACEHOLDER;
        dist_comp_dropdown.ItemsData = "";
        dist_comp_dropdown.Value = "";
        dist_comp_dropdown.Enable = "off";
        dist_comp_dropdown.Tooltip = "Case (amplitude, frequency) to plot at every downstream position. St from the measured wingbeat frequency and wind speed, averaged over the positions";

        dist_comp_button.ValueChangedFcn = @(src, event) dist_comp_change(src, event, dist_comp_dropdown);
        dist_comp_dropdown.ValueChangedFcn = @(src, event) dist_comp_case_change(src, event, plot_panel, lbox);

        param_panel = uipanel(sidebar_grid);
        param_panel.Layout.Row = 12;
        param_panel.Layout.Column = 1;
        param_panel.Title = "Plot Parameters";
        param_panel.TitlePosition = 'centertop';

        param_grid = uigridlayout(param_panel, [6, 1]);
        param_grid.ColumnWidth = {'1x'};
        param_grid.RowHeight = {204, 30, 25, 30, 30, 30};
        param_grid.Padding = [10 8 10 8];
        param_grid.RowSpacing = 4;

        % Variables: the type (filters the lists) and up to NUM_VARS
        % variables, numbered in plot order (variable 1 takes the left
        % y-axis when the axes are separate)
        var_panel = uipanel(param_grid);
        var_panel.Layout.Row = 1;
        var_panel.Layout.Column = 1;
        var_panel.Title = "Variables";

        % (last row: harmonics of the w_x & w_y and "force: inst" fits)
        var_grid = uigridlayout(var_panel, [obj.NUM_VARS + 2, 2]);
        % label column only as wide as "Type" ('fit'), the rest for the
        % variable names
        var_grid.ColumnWidth = {'fit', '1x'};
        var_grid.RowHeight = repmat({25}, 1, obj.NUM_VARS + 2);
        var_grid.Padding = [4 6 6 6];
        var_grid.RowSpacing = 4;
        var_grid.ColumnSpacing = 3;

        var_type_label = uilabel(var_grid);
        var_type_label.Layout.Row = 1;
        var_type_label.Layout.Column = 1;
        var_type_label.Text = "Type";

        var_type_dropdown = uidropdown(var_grid);
        var_type_dropdown.Layout.Row = 1;
        var_type_dropdown.Layout.Column = 2;
        var_type_dropdown.Items = ["kinematics", "flow", "force", "BA: force", "force: inst", "load cell"];
        var_type_dropdown.Value = "kinematics";

        [init_types, ~, ~] = obj.get_variable_options(var_type_dropdown.Value);
        init_options = ["none", init_types];

        var_dropdowns = gobjects(1, obj.NUM_VARS);
        for k = 1:obj.NUM_VARS
            var_num_label = uilabel(var_grid);
            var_num_label.Layout.Row = k + 1;
            var_num_label.Layout.Column = 1;
            var_num_label.Text = string(k);
            var_num_label.HorizontalAlignment = "center";

            var_dropdowns(k) = uidropdown(var_grid);
            var_dropdowns(k).Layout.Row = k + 1;
            var_dropdowns(k).Layout.Column = 2;
            var_dropdowns(k).Items = init_options;
            var_dropdowns(k).Value = "none";
        end

        fit_H_label = uilabel(var_grid);
        fit_H_label.Layout.Row = obj.NUM_VARS + 2;
        fit_H_label.Layout.Column = 1;
        fit_H_label.Text = "Fit H";
        fit_H_spinner = uispinner(var_grid);
        fit_H_spinner.Layout.Row = obj.NUM_VARS + 2;
        fit_H_spinner.Layout.Column = 2;
        fit_H_spinner.Limits = [1 60];
        fit_H_spinner.Step = 1;
        fit_H_spinner.RoundFractionalValues = "on";
        fit_H_spinner.Value = obj.lift_fit_H;
        fit_H_spinner.Tooltip = "Harmonics of the lift fits: force w_x & w_y and all force: inst curves " + ...
            "(lowered per wingbeat where its frames can't resolve them: (N-1)/2 for y*w_x or x*w_y " + ...
            "alone, (2N-1)/2 for w_x & w_y, N frames per wingbeat)";
        fit_H_spinner.ValueChangedFcn = @(src, event) fit_H_change(src, event, plot_panel);

        b6 = uibutton(param_grid, "state");
        b6.Layout.Row = 2;
        b6.Layout.Column = 1;
        b6.Text = "PIV Body Sub";
        b6.FontSize = 18;
        b6.BackgroundColor = [1 1 1];
        b6.ValueChangedFcn = @(src, event) PIV_sub_change(src, event, plot_panel);

        % Steady case used for the subtraction, matched to each
        % selection's downstream position (and amplitude for body/gliding)
        PIV_sub_dropdown = uidropdown(param_grid);
        PIV_sub_dropdown.Layout.Row = 3;
        PIV_sub_dropdown.Layout.Column = 1;
        PIV_sub_dropdown.Items = ["ring", "body", "gliding", "freestream"];
        PIV_sub_dropdown.Value = obj.PIV_sub_case;
        PIV_sub_dropdown.Tooltip = "Steady case subtracted (e.g. for x3_wings_20deg_4Hz: ring = x3_ring, body = x3_body_20deg_0Hz, gliding = x3_wings_20deg_0Hz, freestream = freestream, the empty test section)";
        PIV_sub_dropdown.ValueChangedFcn = @(src, event) PIV_sub_case_change(src, event, plot_panel);

        % Convection Shift and, next to it, the stroke order: UDU, DUD, DU
        % or UD (as in flowField_UI)
        conv_shift_grid = uigridlayout(param_grid, [1, 2]);
        conv_shift_grid.Layout.Row = 4;
        conv_shift_grid.Layout.Column = 1;
        conv_shift_grid.ColumnWidth = {'1x', 62};
        conv_shift_grid.RowHeight = {'1x'};
        conv_shift_grid.Padding = [0 0 0 0];
        conv_shift_grid.ColumnSpacing = 4;

        conv_shift_button = uibutton(conv_shift_grid, "state");
        conv_shift_button.Layout.Row = 1;
        conv_shift_button.Layout.Column = 1;
        conv_shift_button.Text = "Convection Shift";
        conv_shift_button.FontSize = 12;
        conv_shift_button.Value = obj.conv_shift;
        conv_shift_button.BackgroundColor = obj.get_button_color(obj.conv_shift);
        conv_shift_button.Tooltip = "Phase shift PIV force and flow curves by the convection time from the robot to the imaging plane (kinematics and load cell variables are measured at the robot and aren't shifted)";
        conv_shift_button.ValueChangedFcn = @(src, event) conv_shift_change(src, event, plot_panel);

        stroke_order_dropdown = uidropdown(conv_shift_grid);
        stroke_order_dropdown.Layout.Row = 1;
        stroke_order_dropdown.Layout.Column = 2;
        stroke_order_dropdown.Items = ["UDU", "DUD", "DU", "UD"];
        stroke_order_dropdown.Value = obj.stroke_order;
        stroke_order_dropdown.FontSize = 12;
        stroke_order_dropdown.Enable = obj.conv_shift;
        stroke_order_dropdown.Tooltip = "Order of the strokes across the wingbeat (D = downstroke, U = upstroke). " + ...
            "UDU: downstroke centred. DUD: upstroke centred. DU: starts at the top of the stroke. " + ...
            "UD: starts at the bottom. All curves are shifted together, using the stroke reversals " + ...
            "in the wing position. Requires Convection Shift";
        stroke_order_dropdown.ValueChangedFcn = @(src, event) stroke_order_change(src, event, plot_panel);

        % Stroke reversal lines, upstroke/downstroke labels and downstroke
        % shading. Turned on with Convection Shift, unavailable without it.
        label_stroke_button = uibutton(param_grid, "state");
        label_stroke_button.Layout.Row = 5;
        label_stroke_button.Layout.Column = 1;
        label_stroke_button.Text = "Label Stroke";
        label_stroke_button.FontSize = 18;
        label_stroke_button.Value = obj.label_stroke;
        label_stroke_button.Enable = obj.conv_shift;
        label_stroke_button.BackgroundColor = obj.get_button_color(obj.label_stroke);
        label_stroke_button.Tooltip = "Mark stroke reversals (from the phase-averaged wing position) and label upstroke / downstroke. Requires Convection Shift";
        label_stroke_button.ValueChangedFcn = @(src, event) label_stroke_change(src, event, plot_panel);

        markers_button = uibutton(param_grid, "state");
        markers_button.Layout.Row = 6;
        markers_button.Layout.Column = 1;
        markers_button.Text = "Markers On";
        markers_button.FontSize = 18;
        markers_button.Value = obj.markers_on;
        markers_button.BackgroundColor = obj.get_button_color(obj.markers_on);
        markers_button.Tooltip = "Draw a marker at every point of the curves (several cases: the marker shows the variable). Off: lines only";
        markers_button.ValueChangedFcn = @(src, event) markers_change(src, event, plot_panel);

        for var_dropdown = var_dropdowns
            var_dropdown.ValueChangedFcn = @(src, event) updateVariableSelection(src, event, plot_panel, var_dropdowns);
        end
        var_type_dropdown.ValueChangedFcn = @(src, event) updateVariableType(src, event, plot_panel, var_dropdowns);

        load_cell_toggle = uibutton(sidebar_grid, "state");
        load_cell_toggle.Layout.Row = 13;
        load_cell_toggle.Layout.Column = 1;
        load_cell_toggle.Text = phaseAvg_UI.get_button_text(false, "Load Cell");
        load_cell_toggle.FontSize = 18;
        load_cell_toggle.BackgroundColor = [1 1 1];

        load_cell_panel = uipanel(sidebar_grid);
        load_cell_panel.Layout.Row = 14;
        load_cell_panel.Layout.Column = 1;
        load_cell_panel.Title = "Load Cell";
        load_cell_panel.TitlePosition = 'centertop';
        load_cell_panel.Visible = "off";

        load_cell_grid = uigridlayout(load_cell_panel, [3, 1]);
        load_cell_grid.ColumnWidth = {'1x'};
        load_cell_grid.RowHeight = {22, 25, 30};
        load_cell_grid.Padding = [10 8 10 8];
        load_cell_grid.RowSpacing = 4;

        % Load cell data used by the load cell variables (Variable Type
        % "load cell")
        force_data_label = uilabel(load_cell_grid);
        force_data_label.Layout.Row = 1;
        force_data_label.Layout.Column = 1;
        force_data_label.Text = "Force Data";

        force_data_dropdown = uidropdown(load_cell_grid);
        force_data_dropdown.Layout.Row = 2;
        force_data_dropdown.Layout.Column = 1;
        force_data_dropdown.Items = obj.load_cell_types;
        force_data_dropdown.Value = obj.load_cell_types(obj.load_cell_names == obj.load_cell_force_var);
        force_data_dropdown.ValueChangedFcn = @(src, event) load_cell_force_var_change(src, event, plot_panel);

        b7 = uibutton(load_cell_grid, "state");
        b7.Layout.Row = 3;
        b7.Layout.Column = 1;
        b7.Text = "Force Body Sub";
        b7.FontSize = 18;
        b7.BackgroundColor = [1 1 1];
        b7.ValueChangedFcn = @(src, event) force_sub_change(src, event, plot_panel);

        load_cell_toggle.ValueChangedFcn = @(src, event) load_cell_toggle_change(src, event, load_cell_panel);

        b77 = uibutton(sidebar_grid, "state");
        b77.Layout.Row = 15;
        b77.Layout.Column = 1;
        b77.Text = "Live Calculate";
        b77.FontSize = 18;
        b77.BackgroundColor = [1 1 1];
        b77.ValueChangedFcn = @(src, event) calc_change(src, event, plot_panel);

        align_std_grid = uigridlayout(sidebar_grid, [1, 2]);
        align_std_grid.Layout.Row = 16;
        align_std_grid.Layout.Column = 1;
        align_std_grid.ColumnWidth = {'1x', '1x'};
        align_std_grid.RowHeight = {'1x'};
        align_std_grid.Padding = [0 0 0 0];
        align_std_grid.ColumnSpacing = 6;

        b88 = uibutton(align_std_grid, "state");
        b88.Layout.Row = 1;
        b88.Layout.Column = 1;
        b88.Text = "Align";
        b88.FontSize = 18;
        b88.BackgroundColor = [1 1 1];

        % cross-correlation behind the alignment (only with Align on)
        corr_button = uibutton(align_std_grid, "state");
        corr_button.Layout.Row = 1;
        corr_button.Layout.Column = 2;
        corr_button.Text = "Corr";
        corr_button.FontSize = 18;
        corr_button.BackgroundColor = [1 1 1];
        corr_button.Enable = obj.align_bool;
        corr_button.Tooltip = "Show the cross-correlation used to align each curve with the first (instead of the curves), marking the lag applied";
        corr_button.ValueChangedFcn = @(src, event) corr_change(src, event, plot_panel);

        b88.ValueChangedFcn = @(src, event) align_change(src, event, plot_panel, corr_button);

        y_mean_grid = uigridlayout(sidebar_grid, [1, 2]);
        y_mean_grid.Layout.Row = 17;
        y_mean_grid.Layout.Column = 1;
        y_mean_grid.ColumnWidth = {'1x', '1x'};
        y_mean_grid.Padding = [0 0 0 0];
        y_mean_grid.ColumnSpacing = 6;

        b99 = uibutton(y_mean_grid, "state");
        b99.Layout.Row = 1;
        b99.Layout.Column = 1;
        b99.Text = "Separate Y-Axis";
        b99.FontSize = 10;
        b99.BackgroundColor = [1 1 1];
        b99.ValueChangedFcn = @(src, event) separate_y_axis_change(src, event, plot_panel);

        b100 = uibutton(y_mean_grid, "state");
        b100.Layout.Row = 1;
        b100.Layout.Column = 2;
        b100.Text = "Mean Subtraction";
        b100.FontSize = 10;
        b100.BackgroundColor = [1 1 1];
        b100.ValueChangedFcn = @(src, event) mean_subtraction_change(src, event, plot_panel);


        % Remaining file output controls.
        % shaded +/- 1 SD band around load cell and BA PIV force curves
        % next to it: which band the HRPP curves get (hrpp_err_method)
        std_grid = uigridlayout(sidebar_grid, [1, 2]);
        std_grid.Layout.Row = 18;
        std_grid.Layout.Column = 1;
        std_grid.ColumnWidth = {'1x', '1x'};
        std_grid.RowHeight = {'1x'};
        std_grid.Padding = [0 0 0 0];
        std_grid.ColumnSpacing = 6;

        std_button = uibutton(std_grid, "state");
        std_button.Layout.Row = 1;
        std_button.Layout.Column = 1;
        std_button.Text = "+/- 1 SD";
        std_button.FontSize = 16;
        std_button.Value = obj.std_band;
        std_button.BackgroundColor = obj.get_button_color(obj.std_band);
        std_button.ValueChangedFcn = @(src, event) std_band_change(src, event, plot_panel);

        hrpp_err_dropdown = uidropdown(std_grid);
        hrpp_err_dropdown.Layout.Row = 1;
        hrpp_err_dropdown.Layout.Column = 2;
        hrpp_err_dropdown.Items = ["HRPP: frame SD", "HRPP: SE resid", "HRPP: SE frames"];
        hrpp_err_dropdown.ItemsData = ["frame_sd", "se_resid", "se_frames"];
        hrpp_err_dropdown.Value = obj.hrpp_err_method;
        hrpp_err_dropdown.FontSize = 12;
        hrpp_err_dropdown.Tooltip = "Band on HRPP curves. frame SD: per-frame scatter of the same case's HR (or binned) " + ...
            "BA force, like the binned and HR bands. SE resid: 95% band of the curve, noise from its residuals. " + ...
            "SE frames: 95% band of the curve, noise = binned per-frame SD / sqrt(frames per bin) " + ...
            "(also covers x*w_y through the time integral of the per-frame w_y rate)";
        hrpp_err_dropdown.ValueChangedFcn = @(src, event) hrpp_err_change(src, event, plot_panel);

        % Normalize X-axis (t/T vs s) / Normalize Y-axis (coefficients)
        norm_grid = uigridlayout(sidebar_grid, [1, 2]);
        norm_grid.Layout.Row = 19;
        norm_grid.Layout.Column = 1;
        norm_grid.ColumnWidth = {'1x', '1x'};
        norm_grid.RowHeight = {'1x'};
        norm_grid.Padding = [0 0 0 0];
        norm_grid.ColumnSpacing = 6;

        x_norm_button = uibutton(norm_grid, "state");
        x_norm_button.Layout.Row = 1;
        x_norm_button.Layout.Column = 1;
        x_norm_button.Text = "Normalize X-axis";
        x_norm_button.FontSize = 12;
        x_norm_button.Value = obj.x_norm;
        x_norm_button.BackgroundColor = obj.get_button_color(obj.x_norm);
        x_norm_button.Tooltip = "On: time over the wingbeat period (t/T). Off: time in seconds, each curve scaled by its case's measured wingbeat period (freq_avg)";
        x_norm_button.ValueChangedFcn = @(src, event) x_norm_change(src, event, plot_panel);

        y_norm_button = uibutton(norm_grid, "state");
        y_norm_button.Layout.Row = 1;
        y_norm_button.Layout.Column = 2;
        y_norm_button.Text = "Normalize Y-axis";
        y_norm_button.FontSize = 12;
        y_norm_button.Value = obj.y_norm;
        y_norm_button.BackgroundColor = obj.get_button_color(obj.y_norm);
        y_norm_button.Tooltip = "Forces (PIV, BA, inst, load cell lift / drag) as coefficients F / (1/2 rho U_inf^2 S), load cell pitch moment / (1/2 rho U_inf^2 S c), S the area of both wings (2 x calimero_wing_area = 24,000 mm^2), c the chord, with each case's rho_act and U_inf = U_act * U. Flow variables are already dimensionless; kinematics and electrical variables are not changed";
        y_norm_button.ValueChangedFcn = @(src, event) y_norm_change(src, event, plot_panel);

        fnl = uilabel(sidebar_grid);
        fnl.Layout.Row = 20;
        fnl.Layout.Column = 1;
        fnl.HorizontalAlignment = "center";
        fnl.Text = "File Name";

        ef = uieditfield(sidebar_grid);
        ef.Layout.Row = 21;
        ef.Layout.Column = 1;
        ef.Placeholder = "test";

        % Button to export data on plot to .mat file
        b10 = uibutton(sidebar_grid);
        b10.Layout.Row = 22;
        b10.Layout.Column = 1;
        b10.Text = "Export Data";
        b10.ButtonPushedFcn = @(src, event) exportData(src, event, ef);

        b4 = uibutton(sidebar_grid);
        b4.Layout.Row = 23;
        b4.Layout.Column = 1;
        b4.Text = "Save Fig";
        b4.FontSize = 18;
        b4.BackgroundColor = [1 1 1];
        b4.ButtonPushedFcn = @(src, event) save_figure(src, event, plot_panel);

        % Set up plot titles and axes
        obj.update_plot(plot_panel);

        %-----------------------------------------------------%
        %-----------------------------------------------------%
        % Callback functions to respond to user inputs. These
        % functions must be nested inside this function otherwise
        % they will reference the object snapshot at the time the
        % callback function was defined rather than updating with
        % the object
        %-----------------------------------------------------%
        %-----------------------------------------------------%

        % update source mode and refresh dependent dropdowns
        function source_change(src, ~, type_dropdown, freq_dropdown, amp_dropdown, version_dropdown, plot_panel)
            obj.source_mode = string(src.Value);
            obj.reset_type_options_for_source();
            refresh_type_dropdown(type_dropdown);
            obj.update_frequency_dropdown(freq_dropdown);
            obj.update_amp_dropdown(amp_dropdown);
            obj.update_version_dropdown(version_dropdown);
            if obj.dist_comp
                refresh_dist_comp_dropdown(dist_comp_dropdown);
            end
            obj.update_plot(plot_panel);
        end

        % Distance Comp on: list the source's amplitude / frequency cases
        % (sorted by St) in the dropdown. Off: grey it out, keep the list
        function dist_comp_change(src, ~, dist_comp_dropdown)
            obj.dist_comp = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.dist_comp);
            if obj.dist_comp
                refresh_dist_comp_dropdown(dist_comp_dropdown);
            else
                dist_comp_dropdown.Enable = "off";
            end
        end

        function refresh_dist_comp_dropdown(dist_comp_dropdown)
            groups = obj.get_dist_comp_groups();
            dist_comp_dropdown.Items = [obj.DIST_COMP_PLACEHOLDER; groups.label];
            dist_comp_dropdown.ItemsData = [""; groups.key];
            dist_comp_dropdown.Value = "";
            dist_comp_dropdown.Enable = "on";
        end

        % Replace the case list with the picked case at every downstream
        % position (with the RPCA / HR / HRPP variant currently selected)
        function dist_comp_case_change(src, ~, plot_panel, lbox)
            key = string(src.Value);
            if key == ""
                return
            end
            [amp, freq] = obj.parse_dist_comp_key(key);
            [types, versions] = obj.get_dist_comp_cases(amp, freq);

            case_names = strings(1, numel(types));
            for n = 1:numel(types)
                case_names(n) = obj.get_list_case_name(types(n), amp, freq, versions(n));
            end

            lbox.Items = cellstr(case_names);
            obj.selection = case_names;
            obj.update_plot(plot_panel);
        end

        function refresh_type_dropdown(type_dropdown)
            if isempty(obj.distance_labels)
                type_dropdown.Items = "No flapper data";
                type_dropdown.Value = "No flapper data";
                type_dropdown.Enable = "off";
                return
            end

            type_dropdown.Enable = "on";
            type_dropdown.Items = [obj.distance_labels(:); "all"];
            if obj.sel_type == "all"
                type_dropdown.Value = "all";
            else
                type_dropdown.Value = string(obj.type_distance_dict(char(obj.sel_type)));
            end
        end

        % update type variable with new value selected by user
        function type_change(src, ~, freq_dropdown, amp_dropdown, version_dropdown)
            if src.Value == "all"
                obj.sel_type = string(src.Value);
            else
                obj.sel_type = string(obj.distance_type_dict(char(src.Value)));
            end

            % keep the selected amplitude / frequency when the new
            % position has that case
            obj.keep_selection_for_type();
            obj.update_frequency_dropdown(freq_dropdown);
            obj.update_amp_dropdown(amp_dropdown);
            obj.update_version_dropdown(version_dropdown);
        end

        % update frequency variable with new value selected by user
        function freq_change(src, ~, amp_dropdown, version_dropdown)
            if strcmp(src.Value, "all")
            obj.sel_freq = -1;
            else
            obj.sel_freq = str2double(regexp(src.Value, '\d+', 'match'));
            end
            
            obj.update_amp_dropdown(amp_dropdown);
            obj.update_version_dropdown(version_dropdown);
        end

        % update speed variable with new value selected by user
        function amp_change(src, ~, freq_dropdown, version_dropdown)
            if strcmp(src.Value, "all")
                obj.sel_amp = -1;
            else
                obj.sel_amp = str2double(regexp(src.Value, '\d+', 'match'));
            end

            obj.update_frequency_dropdown(freq_dropdown);
            obj.update_version_dropdown(version_dropdown);
        end

        function version_change(src, ~)
            obj.sel_version = string(src.Value);
        end

        function PIV_sub_change(src, ~, plot_panel)
            obj.PIV_sub = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.PIV_sub);
            obj.update_plot(plot_panel);
        end

        function PIV_sub_case_change(src, ~, plot_panel)
            obj.PIV_sub_case = string(src.Value);
            if obj.PIV_sub
                obj.update_plot(plot_panel);
            end
        end

        function conv_shift_change(src, ~, plot_panel)
            obj.conv_shift = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.conv_shift);

            % Label Stroke follows Convection Shift: on by default when it
            % is turned on, forced off and disabled when it is turned off
            obj.label_stroke = obj.conv_shift;
            label_stroke_button.Value = obj.label_stroke;
            label_stroke_button.Enable = obj.conv_shift;
            label_stroke_button.BackgroundColor = obj.get_button_color(obj.label_stroke);

            % the stroke order only means something in the wing phase, so
            % it needs the convection shift too; reset when it goes off
            if ~obj.conv_shift
                obj.stroke_order = "UDU";
                stroke_order_dropdown.Value = obj.stroke_order;
            end
            stroke_order_dropdown.Enable = obj.conv_shift;

            obj.update_plot(plot_panel);
        end

        function stroke_order_change(src, ~, plot_panel)
            obj.stroke_order = string(src.Value);
            if ~obj.conv_shift
                obj.stroke_order = "UDU";
                src.Value = obj.stroke_order;
            end
            obj.update_plot(plot_panel);
        end

        function markers_change(src, ~, plot_panel)
            obj.markers_on = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.markers_on);
            obj.update_plot(plot_panel);
        end

        function label_stroke_change(src, ~, plot_panel)
            obj.label_stroke = src.Value && obj.conv_shift;
            src.Value = obj.label_stroke;
            src.BackgroundColor = obj.get_button_color(obj.label_stroke);
            obj.update_plot(plot_panel);
        end

        % HRPP is a different method from the binned HR / RPCA variants,
        % so it can't be combined with them (as in timeAvg_UI)
        function RPCA_change(src, ~)
            obj.RPCA = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.RPCA);
            if obj.RPCA, set_HRPP(false); end
        end

        function HR_change(src, ~)
            obj.HR = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.HR);
            if obj.HR, set_HRPP(false); end
        end

        function HRPP_change(src, ~)
            set_HRPP(src.Value);
            if obj.HRPP
                obj.HR = false;
                hr_button.Value = false;
                hr_button.BackgroundColor = obj.get_button_color(false);
                obj.RPCA = false;
                rpca_button.Value = false;
                rpca_button.BackgroundColor = obj.get_button_color(false);
            end
        end

        function set_HRPP(value)
            obj.HRPP = value;
            hrpp_button.Value = value;
            hrpp_button.BackgroundColor = obj.get_button_color(value);
        end

        function force_sub_change(src, ~, plot_panel)
            obj.force_sub = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.force_sub);
            obj.update_plot(plot_panel);
        end

        function fit_H_change(src, ~, plot_panel)
            obj.lift_fit_H = round(src.Value);
            obj.update_plot(plot_panel);
        end

        function x_norm_change(src, ~, plot_panel)
            obj.x_norm = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.x_norm);
            obj.update_plot(plot_panel);
        end

        function y_norm_change(src, ~, plot_panel)
            obj.y_norm = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.y_norm);
            obj.update_plot(plot_panel);
        end

        function std_band_change(src, ~, plot_panel)
            obj.std_band = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.std_band);
            obj.update_plot(plot_panel);
        end

        function hrpp_err_change(src, ~, plot_panel)
            obj.hrpp_err_method = string(src.Value);
            if obj.std_band
                obj.update_plot(plot_panel);
            end
        end

        function calc_change(src, ~, plot_panel)
            obj.calc_bool = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.calc_bool);
            obj.update_plot(plot_panel);
        end

        function align_change(src, ~, plot_panel, corr_button)
            obj.align_bool = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.align_bool);
            corr_button.Enable = obj.align_bool;
            obj.update_plot(plot_panel);
        end

        function corr_change(src, ~, plot_panel)
            obj.corr_bool = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.corr_bool);
            obj.update_plot(plot_panel);
        end

        function separate_y_axis_change(src, ~, plot_panel)
            obj.separate_y_axis_bool = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.separate_y_axis_bool);
            obj.update_plot(plot_panel);
        end

        function mean_subtraction_change(src, ~, plot_panel)
            obj.mean_subtraction_bool = src.Value;
            src.BackgroundColor = obj.get_button_color(obj.mean_subtraction_bool);
            obj.update_plot(plot_panel);
        end

        function load_cell_toggle_change(src, ~, load_cell_panel)
            src.Text = phaseAvg_UI.get_button_text(src.Value, "Load Cell");
            src.BackgroundColor = obj.get_button_color(src.Value);
            row_heights = sidebar_grid.RowHeight;
            if src.Value
                load_cell_panel.Visible = "on";
                row_heights{14} = 125;
            else
                load_cell_panel.Visible = "off";
                row_heights{14} = 0;
            end
            sidebar_grid.RowHeight = row_heights;
        end

        function addToList(~, ~, plot_panel, lbox)
            selection_types = string(obj.available_selections(:,1));
            selection_amps = cell2mat(obj.available_selections(:,2));
            selection_freqs = cell2mat(obj.available_selections(:,3));
            selection_versions = string(obj.available_selections(:,4));

            type_mask = obj.get_source_type_mask(selection_types);
            if obj.sel_type ~= "all"
                type_mask = type_mask & selection_types == obj.sel_type;
            end

            amp_mask = true(size(selection_amps));
            if obj.sel_amp ~= -1
                amp_mask = selection_amps == obj.sel_amp;
            end

            freq_mask = true(size(selection_freqs));
            if obj.sel_freq ~= -1
                freq_mask = selection_freqs == obj.sel_freq;
            end

            version_mask = obj.get_version_mask(selection_versions, obj.sel_version);

            matching_indices = find(type_mask & amp_mask & freq_mask & version_mask);
            type_order = obj.get_type_sort_order(selection_types(matching_indices));
            version_order = obj.get_version_sort_order(selection_versions(matching_indices));
            [~, sort_order] = sortrows([type_order(:),...
                                        selection_amps(matching_indices),...
                                        selection_freqs(matching_indices),...
                                        version_order(:)]);
            matching_indices = matching_indices(sort_order);

            for n = 1:length(matching_indices)
                cur_idx = matching_indices(n);
                case_name = obj.get_list_case_name(selection_types(cur_idx),...
                    selection_amps(cur_idx), selection_freqs(cur_idx), selection_versions(cur_idx));

                if sum(strcmp(string(lbox.Items), case_name)) == 0
                    lbox.Items = [lbox.Items, case_name];
                    obj.selection = [obj.selection, case_name];
                end
            end

            obj.update_plot(plot_panel);
        end

        function removeFromList(~, ~, plot_panel, lbox)
            case_name = lbox.Value;
            % removing value from list that's displayed
            new_list_indices = string(lbox.Items) ~= case_name;
            lbox.Items = lbox.Items(new_list_indices);

            % removing value from list used for plotting
            new_list_indices = obj.selection ~= case_name;
            obj.selection = obj.selection(new_list_indices);
            obj.update_plot(plot_panel);
        end

        function clearList(~, ~, plot_panel, lbox)
            % removing value from list that's displayed
            new_list_indices = [];
            lbox.Items = lbox.Items(new_list_indices);

            % removing value from list used for plotting
            obj.selection = [];
            obj.update_plot(plot_panel);
        end

        function updateVariableSelection(~, ~, plot_panel, var_dropdowns)
            selected_values = string({var_dropdowns.Value});
            obj.inds = [];

            for n = 1:length(selected_values)
                if selected_values(n) == "none"
                    continue
                end

                cur_ind = obj.resolve_variable(selected_values(n), obj.var_type);
                if ~isempty(cur_ind) && ~ismember(cur_ind, obj.inds)
                    obj.inds = [obj.inds cur_ind];
                end
            end

            obj.update_plot(plot_panel);
        end

        function updateVariableType(src, ~, plot_panel, var_dropdowns)
            old_type = obj.var_type;
            obj.var_type = string(src.Value);
            for k = 1:length(var_dropdowns)
                updateDropdownItems(old_type, obj.var_type, var_dropdowns(k));
            end
            updateVariableSelection([], [], plot_panel, var_dropdowns);
        end

        % A variable picked under another type stays selected and keeps
        % its meaning: shown under its name in the new type if that type
        % lists the same variable, else as "<type> | <name>" (several
        % types use the same names, e.g. y*w_x in force and force: inst)
        function updateDropdownItems(old_type, new_type, dropdown)
            current_value = string(dropdown.Value);
            idx = obj.resolve_variable(current_value, old_type);
            if ~isempty(idx)
                [new_types, new_names] = obj.get_variable_options(new_type);
                m = find(new_names == obj.active_names(idx), 1);
                if ~isempty(m)
                    current_value = new_types(m);
                elseif ~contains(current_value, " | ")
                    current_value = old_type + " | " + current_value;
                end
            end
            dropdown.Items = obj.get_dropdown_items(new_type, current_value);
            dropdown.Value = current_value;
        end

        function load_cell_force_var_change(src, ~, plot_panel)
            obj.load_cell_force_var = obj.load_cell_dict(src.Value);
            obj.update_plot(plot_panel);
        end

        function exportData(~, ~, ef)
            filename = [ef.Value '.mat'];
            curves = obj.plot_curves;
            save(filename, "curves")
        end

        function save_figure(~, ~, plot_panel)
            obj.saveFig = true;
            obj.update_plot(plot_panel);
            obj.saveFig = false;
        end

        %-----------------------------------------------------%
        %-----------------------------------------------------%
        
    end
end

methods(Static, Access = private)
    % Helper function to get button text based on state
    function text = get_button_text(is_active, label)
        if is_active
            text = "Hide " + label;
        else
            text = "Show " + label;
        end
    end

end

%% --------------------------------------------------------------
%---------------------------------------------------------------%
%---------------------------------------------------------------%
% The only function contained in this section is update_plot
methods (Access = private)
    function reset_type_options_for_source(obj)
        [selection_types, obj.distance_labels] = obj.get_available_type_options();
        obj.distance_type_dict = obj.build_string_map(obj.distance_labels, selection_types);
        obj.type_distance_dict = obj.build_string_map(selection_types, obj.distance_labels);

        if isempty(selection_types)
            obj.sel_type = "";
            obj.sel_amp = -1;
            obj.sel_freq = -1;
            obj.sel_version = obj.DEFAULT_VERSION_LABEL;
            return
        end

        obj.sel_type = selection_types(1);
        [obj.sel_amp, obj.sel_freq] = obj.get_first_selection(obj.sel_type);
        obj.sel_version = obj.get_first_version(obj.sel_type, obj.sel_amp, obj.sel_freq);
    end

    function map = build_string_map(~, keys, values)
        if isempty(keys)
            map = containers.Map('KeyType', 'char', 'ValueType', 'char');
        else
            map = containers.Map(cellstr(keys), cellstr(values));
        end
    end

    % labels: stb_list_phase_avg's selection labels
    function available_selections = get_phase_avg_selections_from_labels(obj, labels)
        labels = string(labels);
        available_selections = cell(numel(labels), 4);

        for i = 1:numel(labels)
            name = labels(i);

            % Skip body/ring cases
            if ~contains(name, "Hz")
                continue
            end
            [base_name, version] = obj.extract_file_version(name);
            [amp, type, freq] = parse_name(base_name);

            available_selections{i, 1} = type;
            available_selections{i, 2} = amp;
            available_selections{i, 3} = freq;
            available_selections{i, 4} = version;
        end

        available_selections(all(cellfun(@isempty, available_selections), 2), :) = [];
    end

    % File version: whatever follows the "<freq>Hz" part of the name, e.g.
    % x3_wings_20deg_6Hz_coarse -> "coarse", x3_wings_20deg_6Hz_v2 -> "v2"
    % (a trailing _RPCA, _hr or _<HRPP_METHOD> is not part of it: those
    % files are picked with the RPCA / HR / HRPP buttons, so
    % x3_wings_20deg_6Hz_coarse_hr is version
    % "coarse" and x3_wings_20deg_6Hz_hr the default version). No suffix =
    % default version. Version names shouldn't contain "deg" or "Hz"
    % (parse_name reads those).
    function [base_name, version] = extract_file_version(obj, name)
        name = string(name);
        % HRPP files (<case>[_<version>]_<HRPP_METHOD>) are picked with the
        % HRPP button, so the method isn't part of the version either
        is_hrpp = endsWith(name, "_" + obj.HRPP_METHOD);
        if is_hrpp
            name = extractBefore(name, strlength(name) - strlength("_" + obj.HRPP_METHOD) + 1);
        end
        is_rpca = endsWith(name, "_RPCA");
        if is_rpca
            name = extractBefore(name, strlength(name) - strlength("_RPCA") + 1);
        end
        is_hr = endsWith(name, "_hr");
        if is_hr
            name = extractBefore(name, strlength(name) - strlength("_hr") + 1);
        end

        base_name = name;
        version = obj.DEFAULT_VERSION_LABEL;
        parts = split(name, "_");
        hz_idx = find(~cellfun(@isempty, regexp(cellstr(parts), '^\d+(\.\d+)?Hz$', 'once')), 1);
        if ~isempty(hz_idx) && hz_idx < numel(parts)
            version = strjoin(parts(hz_idx+1:end), "_");
            base_name = strjoin(parts(1:hz_idx), "_");
        end

        if is_hr
            base_name = base_name + "_hr";
        end
        if is_rpca
            base_name = base_name + "_RPCA";
        end
        if is_hrpp
            base_name = base_name + "_" + obj.HRPP_METHOD;
        end
    end

    function source_modes = get_available_source_modes(obj)
        selection_types = string(obj.available_selections(:, 1));
        selection_types = selection_types(strlength(selection_types) > 0);
        source_modes = strings(0, 1);

        % new flapper first, so it is the default
        if any(obj.is_new_flapper_type(selection_types))
            source_modes(end + 1, 1) = obj.NEW_FLAPPER_SOURCE_MODE;
        end

        if any(~obj.is_new_flapper_type(selection_types))
            source_modes(end + 1, 1) = obj.OLD_FLAPPER_SOURCE_MODE;
        end
    end

    function mask = get_source_type_mask(obj, selection_types)
        selection_types = string(selection_types);
        if obj.source_mode == obj.NEW_FLAPPER_SOURCE_MODE
            mask = obj.is_new_flapper_type(selection_types);
        else
            mask = ~obj.is_new_flapper_type(selection_types);
        end
    end

    function [selection_types, selection_labels] = get_available_type_options(obj)
        available_types = unique(string(obj.available_selections(:, 1)), 'stable');
        available_types = available_types(strlength(available_types) > 0);
        available_types = available_types(obj.get_source_type_mask(available_types));
        selection_types = obj.get_ordered_type_options(available_types);
        selection_labels = strings(length(selection_types), 1);

        for i = 1:length(selection_types)
            selection_labels(i) = obj.get_type_label(selection_types(i));
        end

        selection_labels = obj.disambiguate_duplicate_type_labels(selection_types, selection_labels);
    end

    function mask = get_type_mask(~, selection_types, selected_type)
        if string(selected_type) == "all"
            mask = true(size(selection_types));
        else
            mask = selection_types == string(selected_type);
        end
    end

    function [amp, freq] = get_first_selection(obj, selected_type)
        selection_types = string(obj.available_selections(:, 1));
        mask = obj.get_source_type_mask(selection_types) & obj.get_type_mask(selection_types, selected_type);
        first_index = find(mask, 1);

        amp = obj.available_selections{first_index, 2};
        freq = obj.available_selections{first_index, 3};
    end

    % After the position (type) changes: keep the selected amplitude and
    % frequency if the new type has that case. If only the amplitude (or
    % only the frequency) exists there, keep it and take the first
    % available value of the other; otherwise start from the type's first
    % case. "all" (-1) is kept when the type has any case.
    function keep_selection_for_type(obj)
        prev_amp = obj.sel_amp;
        prev_freq = obj.sel_freq;
        all_amps = obj.get_amp_options(obj.sel_type, -1);
        if isempty(all_amps)
            [obj.sel_amp, obj.sel_freq] = obj.get_first_selection(obj.sel_type);
            return
        end

        if prev_amp == -1 || ismember(prev_amp, all_amps)
            freqs = obj.get_freq_options(obj.sel_type, prev_amp);
            if prev_freq == -1 || ismember(prev_freq, freqs)
                return % case exists: keep both
            end
            obj.sel_freq = freqs(1); % keep the amplitude
            return
        end

        amps = obj.get_amp_options(obj.sel_type, prev_freq);
        if prev_freq ~= -1 && ~isempty(amps)
            obj.sel_amp = amps(1); % keep the frequency
            return
        end
        [obj.sel_amp, obj.sel_freq] = obj.get_first_selection(obj.sel_type);
    end

    function version = get_first_version(obj, selected_type, selected_amp, selected_freq)
        versions = obj.get_version_options(selected_type, selected_amp, selected_freq);
        if isempty(versions)
            version = obj.DEFAULT_VERSION_LABEL;
        else
            version = versions(1);
        end
    end

    function freqs = get_freq_options(obj, selected_type, selected_amp)
        selection_types = string(obj.available_selections(:, 1));
        selection_amps = cell2mat(obj.available_selections(:, 2));
        selection_freqs = cell2mat(obj.available_selections(:, 3));

        mask = obj.get_source_type_mask(selection_types) & obj.get_type_mask(selection_types, selected_type);
        if selected_amp ~= -1
            mask = mask & selection_amps == selected_amp;
        end

        freqs = unique(selection_freqs(mask));
    end

    function amps = get_amp_options(obj, selected_type, selected_freq)
        selection_types = string(obj.available_selections(:, 1));
        selection_amps = cell2mat(obj.available_selections(:, 2));
        selection_freqs = cell2mat(obj.available_selections(:, 3));

        mask = obj.get_source_type_mask(selection_types) & obj.get_type_mask(selection_types, selected_type);
        if selected_freq ~= -1
            mask = mask & selection_freqs == selected_freq;
        end

        amps = unique(selection_amps(mask));
    end

    function versions = get_version_options(obj, selected_type, selected_amp, selected_freq)
        selection_types = string(obj.available_selections(:, 1));
        selection_amps = cell2mat(obj.available_selections(:, 2));
        selection_freqs = cell2mat(obj.available_selections(:, 3));
        selection_versions = string(obj.available_selections(:, 4));

        mask = obj.get_source_type_mask(selection_types) & obj.get_type_mask(selection_types, selected_type);
        if selected_amp ~= -1
            mask = mask & selection_amps == selected_amp;
        end

        if selected_freq ~= -1
            mask = mask & selection_freqs == selected_freq;
        end

        versions = obj.sort_version_options(selection_versions(mask));
    end

    function update_frequency_dropdown(obj, dropdown)
        freqs = obj.get_freq_options(obj.sel_type, obj.sel_amp);
        dropdown.Items = [string(freqs(:)) + " Hz"; "all"];
        if obj.sel_freq == -1
            dropdown.Value = "all";
        elseif isempty(freqs)
            obj.sel_freq = -1;
            dropdown.Value = "all";
        elseif ~ismember(obj.sel_freq, freqs)
            obj.sel_freq = freqs(1);
            dropdown.Value = string(obj.sel_freq) + " Hz";
        else
            dropdown.Value = string(obj.sel_freq) + " Hz";
        end
    end

    function update_amp_dropdown(obj, dropdown)
        amps = obj.get_amp_options(obj.sel_type, obj.sel_freq);
        dropdown.Items = [string(amps(:)) + " deg"; "all"];
        if obj.sel_amp == -1
            dropdown.Value = "all";
        elseif isempty(amps)
            obj.sel_amp = -1;
            dropdown.Value = "all";
        elseif ~ismember(obj.sel_amp, amps)
            obj.sel_amp = amps(1);
            dropdown.Value = string(obj.sel_amp) + " deg";
        else
            dropdown.Value = string(obj.sel_amp) + " deg";
        end
    end

    function update_version_dropdown(obj, dropdown)
        versions = obj.get_version_options(obj.sel_type, obj.sel_amp, obj.sel_freq);
        if isempty(versions)
            obj.sel_version = obj.DEFAULT_VERSION_LABEL;
            dropdown.Items = obj.DEFAULT_VERSION_LABEL;
            dropdown.Value = obj.DEFAULT_VERSION_LABEL;
            return
        end

        dropdown.Items = [versions(:); "all"];
        if obj.sel_version == "all"
            dropdown.Value = "all";
        elseif ~ismember(obj.sel_version, versions)
            obj.sel_version = versions(1);
            dropdown.Value = obj.sel_version;
        else
            dropdown.Value = obj.sel_version;
        end
    end

    function mask = get_version_mask(obj, selection_versions, selected_version)
        if string(selected_version) == "all"
            mask = true(size(selection_versions));
        else
            mask = string(selection_versions) == string(selected_version);
        end
    end

    function versions = sort_version_options(obj, versions)
        versions = unique(string(versions), 'stable');
        versions = versions(strlength(versions) > 0);
        default_versions = versions(versions == obj.DEFAULT_VERSION_LABEL);
        numbered_versions = versions(versions ~= obj.DEFAULT_VERSION_LABEL);
        numbered_versions = numbered_versions(:);
        version_numbers = zeros(size(numbered_versions));

        for i = 1:length(numbered_versions)
            version_number = regexp(char(numbered_versions(i)), '^v(\d+)$', 'tokens', 'once');
            if isempty(version_number)
                version_numbers(i) = inf;
            else
                version_numbers(i) = str2double(version_number{1});
            end
        end

        % v1, v2, ... in order, then named versions (e.g. "coarse") A-Z
        [~, sort_order] = sortrows([version_numbers, (1:numel(version_numbers))']);
        is_named = isinf(version_numbers);
        named = sort(numbered_versions(is_named));
        numbered_versions = numbered_versions(sort_order(:));
        numbered_versions = numbered_versions(~ismember(numbered_versions, named));
        versions = [default_versions(:); numbered_versions(:); named(:)];
    end

    function version_order = get_version_sort_order(obj, versions)
        versions = string(versions);
        ordered_versions = obj.sort_version_options(versions);
        [~, version_order] = ismember(versions, ordered_versions);
        version_order(version_order == 0) = length(ordered_versions) + 1;
    end

    function suffix = get_version_suffix(obj, version)
        version = string(version);
        if version == obj.DEFAULT_VERSION_LABEL
            suffix = "";
        else
            suffix = "_" + version;
        end
    end

    % Name of a case in the list of plotted cases, with the RPCA / HR /
    % HRPP variant currently selected (same order phase_avg_STB saves
    % them: <version>_hr_RPCA; HRPP: <version>_<HRPP_METHOD>)
    function case_name = get_list_case_name(obj, type, amp, freq, version)
        case_name = string(type) + "_" + string(amp) + "deg_" + string(freq) + "Hz" +...
            obj.get_version_suffix(version);
        if obj.HRPP
            case_name = case_name + "_" + obj.HRPP_METHOD;
        end
        if obj.HR && ~obj.HRPP
            case_name = case_name + "_hr";
        end
        if obj.RPCA && ~obj.HRPP
            case_name = case_name + "_RPCA";
        end
    end

    % ------------------- Distance Comp -------------------
    % Wing types of the current source that Distance Comp compares
    % (body / ring cases and the MPS position left out)
    function mask = get_dist_comp_type_mask(obj, selection_types)
        selection_types = string(selection_types);
        mask = obj.get_source_type_mask(selection_types) &...
            ~contains(selection_types, "body", "IgnoreCase", true) &...
            ~contains(selection_types, "ring", "IgnoreCase", true) &...
            ~obj.is_new_flapper_type(selection_types, "MPS");
    end

    % Amplitude / frequency cases of the current source, sorted by St:
    % struct with columns key ("20deg_2Hz"), label ("20deg_2Hz (St: 0.21)"),
    % amp, freq, St
    function groups = get_dist_comp_groups(obj)
        selection_types = string(obj.available_selections(:, 1));
        selection_amps = cell2mat(obj.available_selections(:, 2));
        selection_freqs = cell2mat(obj.available_selections(:, 3));

        mask = obj.get_dist_comp_type_mask(selection_types);
        pairs = unique([selection_amps(mask), selection_freqs(mask)], 'rows');

        n = size(pairs, 1);
        groups.amp = pairs(:, 1);
        groups.freq = pairs(:, 2);
        groups.key = strings(n, 1);
        groups.St = NaN(n, 1);
        for i = 1:n
            groups.key(i) = string(pairs(i, 1)) + "deg_" + string(pairs(i, 2)) + "Hz";
            groups.St(i) = obj.get_dist_comp_st(pairs(i, 1), pairs(i, 2));
        end

        % by St (unknown St last), then amplitude, frequency
        St_sort = groups.St;
        St_sort(isnan(St_sort)) = inf;
        [~, order] = sortrows([St_sort, groups.amp, groups.freq]);
        groups.amp = groups.amp(order);
        groups.freq = groups.freq(order);
        groups.key = groups.key(order);
        groups.St = groups.St(order);

        groups.label = groups.key + " (St: " + compose("%.2f", groups.St) + ")";
        groups.label(isnan(groups.St)) = groups.key(isnan(groups.St)) + " (St: n/a)";
    end

    function [amp, freq] = parse_dist_comp_key(~, key)
        tokens = regexp(char(key), '^([\d.]+)deg_([\d.]+)Hz$', 'tokens', 'once');
        amp = str2double(tokens{1});
        freq = str2double(tokens{2});
    end

    % The case at every downstream position of the current source, in
    % position order (x1 ... x5; MPS left out). One version per position: the
    % default if there is one, otherwise the first (v1, v2, ..., named)
    function [types, versions] = get_dist_comp_cases(obj, amp, freq)
        selection_types = string(obj.available_selections(:, 1));
        selection_amps = cell2mat(obj.available_selections(:, 2));
        selection_freqs = cell2mat(obj.available_selections(:, 3));
        selection_versions = string(obj.available_selections(:, 4));

        mask = obj.get_dist_comp_type_mask(selection_types) &...
            selection_amps == amp & selection_freqs == freq;
        types = unique(selection_types(mask), 'stable');
        [~, order] = sort(obj.get_type_sort_order(types));
        types = types(order);
        types = types(:)';

        versions = strings(size(types));
        for i = 1:numel(types)
            type_versions = obj.sort_version_options(selection_versions(mask & selection_types == types(i)));
            versions(i) = type_versions(1);
        end
    end

    % Strouhal number of an amplitude / frequency case, from each
    % position's measured wingbeat frequency and wind speed (freq_avg,
    % U_act * U, as timeAvg_UI's St axis), averaged over the positions.
    % Falls back to the nominal frequency and wind speed when a file
    % lacks the measured ones. Cached: the files are read once.
    function St = get_dist_comp_st(obj, amp, freq)
        cache_key = char(obj.source_mode + "|" + string(amp) + "deg_" + string(freq) + "Hz");
        if isKey(obj.dist_comp_st_cache, cache_key)
            St = obj.dist_comp_st_cache(cache_key);
            return
        end

        if freq == 0
            St = 0;
            obj.dist_comp_st_cache(cache_key) = St;
            return
        end

        [types, versions] = obj.get_dist_comp_cases(amp, freq);
        St_vals = NaN(1, numel(types));
        warn_state = warning('off', 'stb_load:varNotFound');
        cleanup = onCleanup(@() warning(warn_state));
        for i = 1:numel(types)
            label = types(i) + "_" + string(amp) + "deg_" + string(freq) + "Hz" + obj.get_version_suffix(versions(i));
            case_files = obj.find_dist_comp_case_files(label);
            if isempty(case_files)
                continue
            end
            try
                d = stb_load(case_files, "U", "U_act", "freq_avg");
            catch
                continue
            end
            if ~isfield(d, "U")
                continue
            end
            wing_freq = freq;
            if isfield(d, "freq_avg") && any(isfinite(d.freq_avg(:)))
                wing_freq = mean(d.freq_avg(isfinite(d.freq_avg)));
            end
            wind_speed = d.U;
            if isfield(d, "U_act") && isfinite(mean(d.U_act(:)))
                wind_speed = mean(d.U_act(:)) * d.U;
            end
            St_vals(i) = freqToSt(wing_freq, wind_speed, amp);
        end

        St = mean(St_vals, "omitnan");
        obj.dist_comp_st_cache(cache_key) = St;
    end

    % Case files of a case label: the label itself (binned files) or, if
    % only variants of it were processed, the first of them (_hr, _RPCA,
    % _<HRPP_METHOD>); they share U, U_act and freq_avg
    function case_files = find_dist_comp_case_files(obj, label)
        case_files = [];
        label = char(label);
        if isKey(obj.phase_case_map, label)
            case_files = obj.phase_case_map(label);
            return
        end
        variants = string(label) + ["_hr", "_RPCA", "_hr_RPCA", "_" + obj.HRPP_METHOD];
        for k = 1:numel(variants)
            if isKey(obj.phase_case_map, char(variants(k)))
                case_files = obj.phase_case_map(char(variants(k)));
                return
            end
        end
    end

    function selection_types = get_ordered_type_options(obj, available_types)
        available_types = unique(string(available_types(:)), 'stable');
        available_types = available_types(strlength(available_types) > 0);
        selection_types = strings(0, 1);

        for i = 1:length(obj.cur_types)
            type = obj.cur_types(i);
            if any(available_types == type)
                selection_types(end + 1, 1) = type;
            end
        end

        for i = 1:length(obj.new_flapper_downstream_types)
            downstream_type = obj.new_flapper_downstream_types(i);
            matching_types = available_types(obj.is_new_flapper_type(available_types, downstream_type));
            selection_types = [selection_types; matching_types(:)];
        end

        other_types = setdiff(available_types(:), selection_types, 'stable');
        selection_types = [selection_types; other_types(:)];
    end

    % Streamwise distance (m) from the robot to the imaging plane for a
    % case type, NaN if unknown
    function dist = get_downstream_dist(obj, type)
        type = string(type);
        dist = NaN;

        type_index = find(obj.cur_types == type, 1);
        if ~isempty(type_index)
            dist = obj.downstream_dists(type_index);
            return
        end

        downstream_index = obj.get_new_flapper_downstream_index(type);
        if ~isempty(downstream_index)
            dist = obj.new_flapper_downstream_dists(downstream_index);
            return
        end

        % other old flapper types: position set by the UP_ prefix
        if contains(type, "UP_two")
            dist = obj.downstream_dists(3);
        elseif contains(type, "UP_one")
            dist = obj.downstream_dists(2);
        else
            dist = obj.downstream_dists(1);
        end
    end

    function type_order = get_type_sort_order(obj, types)
        types = string(types);
        ordered_types = obj.get_ordered_type_options(types);
        [~, type_order] = ismember(types, ordered_types);
        type_order(type_order == 0) = length(ordered_types) + 1;
    end

    function label = get_type_label(obj, type)
        type = string(type);
        type_index = find(obj.cur_types == type, 1);
        if ~isempty(type_index)
            label = obj.downstream_distance_labels(type_index);
            return
        end

        downstream_index = obj.get_new_flapper_downstream_index(type);
        if ~isempty(downstream_index)
            label = obj.new_flapper_distance_labels(downstream_index);
            return
        end

        label = type;
    end

    function labels = disambiguate_duplicate_type_labels(~, types, labels)
        types = string(types);
        labels = string(labels);
        original_labels = labels;

        for i = 1:length(labels)
            if sum(original_labels == original_labels(i)) > 1
                labels(i) = labels(i) + " (" + strrep(types(i), "_", " ") + ")";
            end
        end
    end

    function mask = is_new_flapper_type(obj, types, downstream_type)
        types = string(types);
        if nargin < 3
            % position-independent cases (freestream) belong to the new set
            mask = ismember(types, position_independent_cases());
            for i = 1:length(obj.new_flapper_downstream_types)
                mask = mask | obj.is_new_flapper_type(types, obj.new_flapper_downstream_types(i));
            end
            return
        end

        downstream_type = string(downstream_type);
        mask = types == downstream_type | startsWith(types, downstream_type + "_");
    end

    function downstream_index = get_new_flapper_downstream_index(obj, type)
        downstream_index = [];
        for i = 1:length(obj.new_flapper_downstream_types)
            if obj.is_new_flapper_type(type, obj.new_flapper_downstream_types(i))
                downstream_index = i;
                return
            end
        end
    end

    % Helper function to get button color based on state
    function color = get_button_color(obj, is_active)
        if is_active
            color = obj.COLOR_ACTIVE;
        else
            color = obj.COLOR_INACTIVE;
        end
    end

    function [types, names, labels] = get_all_variable_options(obj)
        ba_force_types = "BA: " + obj.force_var_types;
        ba_force_names = obj.get_ba_force_names();

        % load cell variables last, so the force / flow index ranges
        % (is_force_index, is_flow_index) are unchanged
        % ("force: inst" after them for the same reason)
        types = [obj.force_var_types, ba_force_types, obj.flow_var_types, obj.kin_var_types, obj.lc_var_types, ...
            "inst: " + obj.inst_var_types];
        names = [obj.force_var_names, ba_force_names, obj.flow_var_names, obj.kin_var_names, obj.lc_var_names, ...
            obj.inst_var_names];
        labels = [obj.force_y_labels, obj.force_y_labels, obj.flow_y_labels, obj.kin_y_labels, obj.lc_y_labels, ...
            obj.inst_y_labels];
    end

    % Before-averaging (BA) force names (lift_before_avg.*, drag_before_avg.*,
    % lift_vel_before_avg, drag_vel_before_avg)
    function tf = is_ba_force_name(~, var_name)
        tf = contains(string(var_name), ["lift_before_avg", "drag_before_avg",...
            "lift_vel_before_avg", "drag_vel_before_avg"]);
    end

    function names = get_ba_force_names(obj)
        % before-averaging (BA) versions of the force variables saved by
        % phase_avg_STB / time_avg_STB (force computed per frame, then
        % averaged): lift.vortX -> lift_before_avg.vortX, and the
        % velocity-only lift_vel / drag_vel -> lift_vel_before_avg /
        % drag_vel_before_avg
        names = regexprep(obj.force_var_names, '\.', "_before_avg" + ".");
        is_vel_only = ismember(names, ["lift_vel", "drag_vel"]);
        names(is_vel_only) = names(is_vel_only) + "_before_avg";
    end

    function [types, names, labels] = get_variable_options(obj, var_type)
        if strcmp(var_type, "kinematics")
            types = obj.kin_var_types;
            names = obj.kin_var_names;
            labels = obj.kin_y_labels;
        elseif strcmp(var_type, "flow")
            types = obj.flow_var_types;
            names = obj.flow_var_names;
            labels = obj.flow_y_labels;
        elseif strcmp(var_type, "force")
            types = obj.force_var_types;
            names = obj.force_var_names;
            labels = obj.force_y_labels;
        elseif strcmp(var_type, "BA: force")
            types = "BA: " + obj.force_var_types;
            names = obj.get_ba_force_names();
            labels = obj.force_y_labels;
            % the (u avg) forces, the omega_y / taper variants, the
            % frozen-flow forces and the extrapolated-field forces have no
            % per-frame (BA) version
            keep = ~contains(obj.force_var_names, ["_uavg", "_ff"]) & ...
                ~ismember(obj.force_var_names, ["lift.vortY_edge", "lift.vortX_taper", "lift.vortXY"]) & ...
                ~ismember(obj.force_var_names, obj.stored_only_force_names);
            types = types(keep); names = names(keep); labels = labels(keep);
        elseif strcmp(var_type, "force: inst")
            types = obj.inst_var_types;
            names = obj.inst_var_names;
            labels = obj.inst_y_labels;
        elseif strcmp(var_type, "load cell")
            types = obj.lc_var_types;
            names = obj.lc_var_names;
            labels = obj.lc_y_labels;
        else
            error("invalid var type")
        end
    end

    % Index (into active_types / active_names) of a Variables dropdown
    % value: a name of var_type, or "<type> | <name>" for a variable kept
    % from another type. [] for "none" or an unknown value.
    function index = resolve_variable(obj, value, var_type)
        index = [];
        value = string(value);
        if value == "none" || strlength(value) == 0
            return
        end
        if contains(value, " | ")
            var_type = extractBefore(value, " | ");
            value = extractAfter(value, " | ");
        end
        try
            [types, names] = obj.get_variable_options(var_type);
            m = find(types == value, 1);
        catch
            m = [];
        end
        if ~isempty(m)
            index = find(obj.active_names == names(m), 1);
        else
            index = find(obj.active_types == value, 1);
        end
    end

    function items = get_dropdown_items(obj, var_type, current_value)
        [types, ~, ~] = obj.get_variable_options(var_type);
        items = ["none", types];

        if current_value ~= "none" && ~ismember(current_value, items)
            items = [items, current_value];
        end
    end

    % Files of the selected phase-averaged case (stb_file_paths struct:
    % .shared, .fields, .integral), from the cases found at start-up
    function case_files = get_phase_avg_case(obj, cur_sel)
        key = char(string(cur_sel));
        if ~isKey(obj.phase_case_map, key)
            error("No phase-averaged files for %s (expected <case>[_<version>]_<method>_fields.mat in Processed Results\\phase_avg\\).", key)
        end
        case_files = obj.phase_case_map(key);
    end

    % True if a .mat file holds the variable (for "a.b" names, the struct a)
    % Frame-to-frame SD within each bin of a BA force (saved by
    % phase_avg_STB as *_before_std next to *_before_avg, same nesting),
    % as a row like the plotted curve. Empty if the file predates it.
    % PIV Body Sub needs no change: it subtracts a time-averaged value, a
    % constant, which leaves the SD as it is.
    % Whether an HR file's BA SDs (*_before_std) are the scatter about the
    % fitted curve (phase_avg_STB marks them in hr.before_std_type).
    % Older HR files hold the scatter about the bin means: noted in the
    % Command Window (reprocess for the residual band).
    function tf = has_hr_residual_std(obj, case_files, cur_sel)
        tf = false;
        if obj.file_has_var(case_files, "hr")
            d = stb_load(case_files, "hr");
            tf = isfield(d.hr, 'before_std_type') && string(d.hr.before_std_type) == "residual";
        end
        if ~tf
            disp("HR SD for " + cur_sel + " is the scatter about the bin means (older processing): " + ...
                "reprocess with phase_avg_STB for the SD about the fit (and a band on the field-based forces)")
        end
    end

    function var_std = get_ba_force_std(obj, case_files, var_name, n, cur_sel)
        var_std = [];
        std_name = replace(string(var_name), "_before_avg", "_before_std");
        if ~obj.file_has_var(case_files, std_name)
            disp("No BA SD (" + std_name + ") saved for " + cur_sel + ...
                " - reprocess with phase_avg_STB for a band")
            return
        end
        top_name = std_name;
        if contains(std_name, ".")
            top_name = extractBefore(std_name, ".");
        end
        d = stb_load(case_files, top_name);
        var_std = eval("d." + std_name);
        if numel(var_std) ~= n
            var_std = [];
            return
        end
        var_std = double(var_std(:)');
    end

    % velocity gradient planar averages (dudx_avg ... dwdz_avg)
    function tf = is_gradient_var(~, var_name)
        tf = ~isempty(regexp(char(var_name), '^d[uvw]d[xyz]_avg$', 'once'));
    end

    % Planar average of a phase-averaged velocity gradient over the
    % trimmed plane, as calc_secondary_vals_common saves it (for files
    % processed before all nine were saved)
    function var = get_gradient_planar_avg(~, case_files, var_name)
        field = erase(string(var_name), "_avg") + "_phase_avg";
        d = stb_load(case_files, "y", "z", field);
        [~, ~, T] = trim_vel_field(d.y, d.z, d.(field), default_trim_bounds());
        var = squeeze(mean(T, [1, 2]));
    end

    % Vorticity transport (stretching/tilting) term, see transport_term_list
    % (a "_ymom" suffix: the same term weighted by y)
    function [vort, grad] = transport_term_fields(~, var_name)
        terms = transport_term_list();
        k = find(string(terms(:, 1)) == erase(string(var_name), "_ymom"), 1);
        vort = ""; grad = "";
        if ~isempty(k)
            vort = string(terms{k, 2}) + "_phase_avg";
            grad = string(terms{k, 3}) + "_phase_avg";
        end
    end

    function tf = can_compute_transport_term(obj, case_files, var_name)
        [vort, grad] = obj.transport_term_fields(var_name);
        tf = strlength(vort) > 0 && obj.file_has_var(case_files, vort) && ...
            obj.file_has_var(case_files, grad);
    end

    % Planar integral of omega_j du_i/dx_j over the trimmed plane, as
    % calc_secondary_vals_common saves it (for files whose _integral file
    % predates the term). Same trimming (trim_vel_field) and trapz
    % integration as the saved values.
    function var = get_transport_term(obj, case_files, var_name)
        [vort, grad] = obj.transport_term_fields(var_name);
        d = stb_load(case_files, "y", "z", vort, grad);
        bounds = default_trim_bounds();
        [y_tr, z_tr, W] = trim_vel_field(d.y, d.z, d.(vort), bounds);
        [~, ~, G] = trim_vel_field(d.y, d.z, d.(grad), bounds);
        term = W .* G;
        if endsWith(string(var_name), "_ymom")
            term = y_tr .* term;    % y from the mirror centreline
        end
        val = trapz(squeeze(y_tr(:,1)), term, 1);
        var = squeeze(trapz(squeeze(z_tr(1,:)), val, 2));
    end

    % Frozen-flow variables (frozen_flow_gradients): the forces lift_ff.*,
    % drag_ff.*, the planar averages *_ff_avg and the divergence check
    % div_slab_* / div_ff_*, computed from the main file for cases whose
    % _integral file predates them
    function tf = can_compute_frozen_var(obj, case_files, var_name)
        var_name = string(var_name);
        is_div = ismember(var_name, ["div_slab_avg", "div_ff_avg", "div_slab_rms", "div_ff_rms"]);
        is_ff = startsWith(var_name, ["lift_ff.", "drag_ff."]) || endsWith(var_name, "_ff_avg") || is_div;
        tf = is_ff && obj.file_has_var(case_files, "dvdx_phase_avg") && ...
            obj.file_has_var(case_files, "dwdx_phase_avg");
        if tf && (endsWith(var_name, "_ff_avg") || is_div)
            tf = obj.file_has_var(case_files, "dudx_phase_avg");
        end
        if tf && is_div
            tf = obj.file_has_var(case_files, "dvdy_phase_avg") && ...
                obj.file_has_var(case_files, "dwdz_phase_avg");
        end
    end

    % Returns a struct d1 with d1.<var_name> (dotted names nested), as
    % loaded from the _integral file. Same trimming and steps as
    % calc_secondary_vals_common.
    function d1 = get_frozen_var(~, case_files, case_name, var_name)
        var_name = string(var_name);
        d1 = struct();
        if startsWith(var_name, "div_")
            % div_<slab|ff>_<avg|rms>
            parts = split(var_name, "_");
            R = get_frozen_flow_fields(case_files, case_name, default_trim_bounds());
            div = R.(parts(2)).div;
            if parts(3) == "avg"
                d1.(var_name) = squeeze(mean(div, [1, 2]));
            else
                d1.(var_name) = squeeze(sqrt(mean(div.^2, [1, 2])));
            end
        elseif endsWith(var_name, "_ff_avg")
            q = erase(extractBefore(var_name, "_ff_avg"), "_");
            R = get_frozen_flow_fields(case_files, case_name, default_trim_bounds());
            d1.(var_name) = squeeze(mean(R.ff.(q), [1, 2]));
        else
            val = get_PIV_force(case_files, case_name, var_name, 1, false, default_trim_bounds());
            parts = split(var_name, ".");
            d1.(parts(1)).(parts(2)) = val;
        end
    end

    function tf = file_has_var(~, src, var_name)
        tf = stb_has_var(src, var_name);
    end

    % Load cell folder for a wing type: Force Measurements of the data root
    % its STB cases came from (the primary root if unknown)
    function force_path = get_force_path(obj, type)
        key = char(string(type));
        force_path = obj.force_path;
        if ~isempty(obj.type_root_map) && isKey(obj.type_root_map, key)
            force_path = force_measurements_dir(string(obj.type_root_map(key)));
        end
    end

    function is_rpca = is_RPCA_selection(~, cur_sel)
        is_rpca = contains(string(cur_sel), "_RPCA");
    end

    function is_hr = is_HR_selection(~, cur_sel)
        is_hr = endsWith(erase(string(cur_sel), "_RPCA"), "_hr");
    end

    % particle method with harmonic regression, e.g. ..._particle_pool_hr20
    function tf = is_particle_hr_selection(~, cur_sel)
        tf = contains(string(cur_sel), "_particle") && ...
            ~isempty(regexp(char(cur_sel), '_hr\d+$', 'once'));
    end

    % Per-frame scatter band for an HRPP (particle harmonic regression)
    % force curve: the BA force SD (ba_name, *_before_avg) of the binned
    % processing of the same case and version, which used the same frames:
    % first its HR file (<case>[_<version>]_hr, SD of the frames about the
    % fitted curve, reprocessed with the residual SD), else its binned file
    % (SD within each bin). [] if neither is there or the bin counts
    % differ.
    function var_std = get_hrpp_frame_std(obj, cur_sel, ba_name, n)
        var_std = [];
        base = regexprep(char(cur_sel), '_particle\w*$', '');
        for key = [string(base) + "_hr", string(base)]
            if ~isKey(obj.phase_case_map, char(key))
                continue
            end
            files = obj.get_phase_avg_case(key);
            if endsWith(key, "_hr")
                % only the SD about the fit (older HR files: about the bin means)
                if ~obj.file_has_var(files, "hr")
                    continue
                end
                dh = stb_load(files, "hr");
                if ~(isfield(dh.hr, 'before_std_type') && string(dh.hr.before_std_type) == "residual")
                    continue
                end
                kind = "residual SD about the HR fit";
            else
                kind = "frame-to-frame SD within each bin";
            end
            var_std = obj.get_ba_force_std(files, ba_name, n, key);
            if ~isempty(var_std)
                disp("HRPP band for " + cur_sel + ": " + kind + " of " + key)
                return
            end
        end
        disp("HRPP band for " + cur_sel + ": no HR or binned file of the same case with " + ba_name + ...
            " and the same bins - using the saved curve standard error instead")
    end

    % +/- half-width of the 95% band on a particle HR curve: 1.96 x the
    % standard error saved by particle_integrals_case as <name><suffix>:
    % "_hr_se" (noise from the curve's residuals; lift.vortX ->
    % lift_hr_se.vortX) or "_hr_se_frames" (noise from the binned per-frame
    % scatter). [] if not saved (older processing).
    function band = get_hr_curve_band(obj, case_files, var_name, n, cur_sel, suffix)
        if nargin < 6, suffix = "_hr_se"; end
        band = [];
        var_name = string(var_name);
        if contains(var_name, ".")
            top_name = extractBefore(var_name, ".") + suffix;
            se_name = top_name + "." + extractAfter(var_name, ".");
        else
            top_name = var_name + suffix;
            se_name = top_name;
        end
        if ~obj.file_has_var(case_files, top_name)
            if suffix == "_hr_se_frames"
                if ~obj.file_has_var(case_files, "hr_band_frames")
                    disp("No frame-scatter SE saved for " + cur_sel + " - rerun main_particle_integrals " + ...
                        "(reuse_fit = true) for it; using the residual SE")
                end
            elseif ~obj.file_has_var(case_files, "hr_band")
                disp("No HR uncertainty saved for " + cur_sel + ...
                    " - rerun main_particle_integrals (the fit is reused) for a band")
            end
            return
        end
        d = stb_load(case_files, top_name);
        try
            se = eval("d." + se_name);
        catch
            if suffix == "_hr_se_frames"
                disp("No " + se_name + " saved for " + cur_sel + " (no per-frame SD for it in the binned file)")
            end
            return   % this series has no band (not a per-bin series)
        end
        if numel(se) ~= n, return; end
        band = 1.96 * double(se(:)');
    end

    function case_label = get_case_label(obj, cur_sel)
        [amp, type, freq] = parse_name(cur_sel);
        distance_label = obj.get_type_label(type);
        version = obj.get_selection_version(cur_sel);

        case_label = strrep(distance_label + ", " + amp + " deg, " + freq + " Hz", "_", " ");
        if version ~= obj.DEFAULT_VERSION_LABEL
            case_label = case_label + ", " + version;
        end

        if obj.is_HR_selection(cur_sel)
            case_label = case_label + " - HR";
        end
        if obj.is_RPCA_selection(cur_sel)
            case_label = case_label + " - RPCA";
        end
        if endsWith(string(cur_sel), "_" + obj.HRPP_METHOD)
            case_label = case_label + " - HRPP";
        end
    end

    function version = get_selection_version(obj, selection)
        [~, version] = obj.extract_file_version(selection);
    end

    % "Corr": circular cross-correlation of each aligned curve with the
    % first one (the reference), as computed in align_signals, plotted in
    % the GUI in place of the aligned curves (and in the hidden save
    % figure). Lag in wingbeats (samples / n); the marker and dashed line
    % show the lag applied, i.e. the peak (circshift by +lag moves the
    % curve later). Correlation divided by (n - 1), so 1 = identical shape
    % at that lag. Fresh axes, so nothing from the curve plot carries over.
    function [ax, ax_target] = plot_alignment_corr(obj, plot_panel, ax, ax_target, corr_curves, lags, n, names)
        delete(ax);
        ax = axes(plot_panel);
        save_fig = ancestor(ax_target, 'figure');
        delete(ax_target);
        ax_target = axes('Parent', save_fig);

        names(strlength(names) == 0) = "curve";
        colors = obj.get_default_selection_colors(numel(corr_curves));
        for a = [ax, ax_target]
            hold(a, "on");
            if isempty(corr_curves)
                text(a, 0.5, 0.5, "Select at least two curves to align", ...
                    "Units", "normalized", "HorizontalAlignment", "center", "FontSize", 14);
                axis(a, "off");
                continue
            end
            h = gobjects(1, numel(corr_curves));
            for i = 1:numel(corr_curves)
                c = corr_curves(i).corr / (n - 1);
                x = corr_curves(i).lags / n;
                col = colors(i, :);
                h(i) = plot(a, x, c, "-", "Color", col, "LineWidth", 2, ...
                    "DisplayName", names(i + 1));
                k = find(corr_curves(i).lags == lags(i), 1);
                plot(a, x(k), c(k), "o", "Color", col, "MarkerFaceColor", col, ...
                    "MarkerSize", 9, "HandleVisibility", "off");
                xline(a, lags(i) / n, "--", sprintf("%+.3f T", lags(i) / n), ...
                    "Color", col, "LineWidth", 1, "HandleVisibility", "off", ...
                    "LabelVerticalAlignment", "bottom", "FontSize", 14);
            end
            yline(a, 0, ":", "Color", [0.5 0.5 0.5], "HandleVisibility", "off");
            grid(a, "on");
            xlim(a, [-0.5 0.5]);
            set(a, "FontSize", 14);
            xlabel(a, "Lag (wingbeats, t/T)");
            ylabel(a, "Normalized cross-correlation");
            title(a, "Aligned to: " + names(1), "Interpreter", "latex");
            legend(a, h, "Location", "best", "Interpreter", "latex");
        end
    end

    % Identifies the load cell curve of a load cell variable: its index,
    % the load cell folder (the downstream position prefix of the STB type
    % is stripped, the load cell is only measured at the robot) and the
    % frequency. get_force picks the latest repeat in that folder at that
    % frequency, so cases with the same key plot the same file.
    function key = get_load_cell_key(obj, index, type, amp, freq)
        freq_key = string(str2double(string(freq)));
        try
            folder = get_force_folder(obj.get_force_path(type), type, amp);
            key = string(index) + "|" + folder + "|" + freq_key + "Hz";
        catch
            % no load cell folder (nothing is plotted anyway)
            key = string(index) + "|" + type + "_" + amp + "deg_" + freq_key + "Hz";
        end
    end

    function tf = shares_load_cell_key(obj, cur_sel, index, key)
        [amp, type, freq] = parse_name(cur_sel);
        tf = obj.get_load_cell_key(index, type, amp, freq) == key;
    end

    % Legend entry of a load cell curve shared by several selected cases
    % (amplitude and frequency, no downstream position)
    function legend_entry = get_load_cell_legend_entry(obj, amp, freq, index)
        legend_entry = strrep(amp + " deg, " + freq + " Hz", "_", " ");
        if length(obj.inds) > 1
            legend_entry = legend_entry + " - " + obj.get_type_legend_label(index);
        end
    end

    % Legend text (LaTeX) of a plotted variable: force / flow expressions
    % in math mode (y*w_x -> $y\,\omega_x$), and the load cell lift / drag
    % as "Load Cell" when every plotted variable is a force of that one
    % component (e.g. y*w_x with lift (LC))
    function label = get_type_legend_label(obj, index)
        type = string(obj.active_types(index));
        if ismember(obj.active_names(index), ["LC_lift", "LC_drag"]) && ...
                strlength(obj.get_single_force_component()) > 0
            label = "Load Cell";
        elseif obj.is_force_index(index) || obj.is_flow_index(index) || obj.is_inst_index(index)
            label = obj.latex_var_label(type);
        else
            label = obj.escape_latex_text(type);
        end
    end

    % y*w_x -> $y\,\omega_x$, (u-U)*w -> $(u-U)\,w$, u'w_x' -> $u'\omega_x'$;
    % a "BA: " prefix and a trailing "(u avg)", "(edge)", ... stay as text,
    % and word labels (Drag - Vorticity, wx - stretch, hel, ...) stay text
    function label = latex_var_label(obj, type)
        type = string(type);
        prefix = "";
        if startsWith(type, "BA: ")
            prefix = "BA: ";
            type = extractAfter(type, 4);
        elseif startsWith(type, "inst: ")
            prefix = "inst: ";
            type = extractAfter(type, 6);
        end
        % "w_x & w_y" -> $\omega_x$ \& $\omega_y$
        if contains(type, " & ")
            parts = strtrim(split(type, "&"));
            for k = 1:numel(parts)
                parts(k) = obj.latex_var_label(parts(k));
            end
            label = prefix + strjoin(parts, " \& ");
            return
        end
        tok = regexp(char(type), '^(.*?)(\s\(.*\))?$', 'tokens', 'once');
        expr = string(tok{1});
        suffix = string(tok{2});
        compact = regexprep(char(expr), '\s*\*\s*', '*');
        if ~isempty(compact) && ~isempty(regexp(compact, '^[uvwUxyzd''/_()\-\*]+$', 'once'))
            math = strrep(compact, '*', '\,'); % * -> small space
            math = regexprep(math, 'w_?([xyz])', '\\omega_$1'); % wx, w_x -> \omega_x
            label = prefix + "$" + string(math) + "$" + obj.escape_latex_text(suffix);
        else
            label = prefix + obj.escape_latex_text(type);
        end
    end

    function text = escape_latex_text(~, text)
        text = regexprep(string(text), '([_%&#])', '\\$1');
    end

    % "lift" / "drag" when every plotted variable is a force (PIV or load
    % cell) of that one component, "" otherwise
    function component = get_single_force_component(obj)
        component = "";
        if isempty(obj.inds) || ~all(arrayfun(@(index) obj.is_force_like_index(index), obj.inds))
            return
        end
        labels = unique(obj.active_labels(obj.inds));
        if isscalar(labels) && labels == "Lift (N)"
            component = "lift";
        elseif isscalar(labels) && labels == "Drag (N)"
            component = "drag";
        end
    end

    % "Lift (N)" -> "Lift Force (N)", "Drag (N)" -> "Drag Force (N)"
    function label = get_force_axis_label(~, label)
        label = string(label);
        label(label == "Lift (N)") = "Lift Force (N)";
        label(label == "Drag (N)") = "Drag Force (N)";
    end

    function legend_entry = get_aligned_legend_entry(obj, cur_sel, index)
        case_label = obj.get_case_label(cur_sel);
        index_label = obj.get_type_legend_label(index);

        if length(obj.selection) > 1 && length(obj.inds) > 1
            legend_entry = case_label + " - " + index_label;
        elseif length(obj.inds) > 1
            legend_entry = index_label;
        else
            legend_entry = case_label;
        end
    end

    % Line style of a case (its place in the selection) when cases and
    % variables are both plotted
    function line_style = get_case_line_style(obj, cur_sel)
        line_style = "-";
        k = find(string(obj.selection) == string(cur_sel), 1);
        if ~isempty(k)
            line_style = obj.CASE_LINE_STYLES(mod(k - 1, numel(obj.CASE_LINE_STYLES)) + 1);
        end
    end

    function line_style = get_index_line_style(obj, index)
        linestyles = ["-", "--", ":", "-."];
        if isempty(obj.inds)
            line_style = "-";
            return
        end

        line_style_idx = find(obj.inds == index, 1);
        if isempty(line_style_idx)
            line_style = "-";
            return
        end

        line_style_idx = mod(line_style_idx - 1, length(linestyles)) + 1;
        line_style = linestyles(line_style_idx);
    end

    function marker = get_force_marker(obj, index)
        markers = ["o", "s", "^", "d", "v", ">", "<", "p", "h", "x", "+", "*"];
        if isempty(obj.inds)
            marker = "o";
            return
        end

        marker_idx = find(obj.inds == index, 1);
        if isempty(marker_idx)
            marker = "o";
            return
        end

        marker_idx = mod(marker_idx - 1, length(markers)) + 1;
        marker = markers(marker_idx);
    end

    function marker = get_piv_force_marker(obj, index)
        if obj.is_force_index(index)
            marker = obj.get_force_marker(index);
        else
            marker = "";
        end
    end

    function tf = is_force_index(obj, index)
        tf = index <= 2 * length(obj.force_var_types);
    end

    function tf = is_flow_index(obj, index)
        num_force = 2 * length(obj.force_var_types); % force + BA: force
        tf = index > num_force && index <= num_force + length(obj.flow_var_types);
    end

    function tf = is_load_cell_index(obj, index)
        tf = startsWith(obj.active_names(index), "LC_");
    end

    % time-resolved lift ("force: inst"), one curve per wingbeat
    function tf = is_inst_index(obj, index)
        tf = startsWith(obj.active_names(index), "inst_lift.");
    end

    % Forces in N that can share one y-axis: PIV forces and load cell
    % lift / drag (not pitch, voltage, ...)
    function tf = is_force_like_index(obj, index)
        tf = obj.is_force_index(index) || obj.is_inst_index(index) || ...
            ismember(obj.active_names(index), ["LC_drag", "LC_lift"]);
    end

    % Variables computed from the imaging plane data, which lag the
    % motor phase by the wake's convection time
    function tf = is_imaging_plane_index(obj, index)
        tf = obj.is_force_index(index) || obj.is_flow_index(index) || obj.is_inst_index(index);
    end

    function relative_idx = get_force_relative_index(obj, index)
        if ~obj.is_force_index(index)
            relative_idx = [];
            return
        end

        relative_idx = mod(index - 1, length(obj.force_var_types)) + 1;
    end

    function [file_path, secondary_file_path] = get_PIV_sub_file_paths(obj, type, amp)
        % Steady (time averaged) case subtracted from a selection when
        % "PIV Body Sub" is on. For x3_wings_20deg_4Hz:
        %   ring    -> x3_ring
        %   body    -> x3_body_20deg_0Hz
        %   gliding -> x3_wings_20deg_0Hz
        %   freestream -> freestream (empty test section, one case for all
        %                 positions, see position_independent_cases)
        type = string(type);
        amp = string(amp);

        % downstream / upstream prefix shared by the steady cases
        prefix = get_downstream_prefix(type, true); % x1-x5, MPS, UP_one, UP_two

        switch obj.PIV_sub_case
            case "ring"
                case_names = prefix + "ring";
            case "body"
                % older body cases were saved without an amplitude
                case_names = [prefix + "body_" + amp + "deg_0Hz", prefix + "body"];
            case "gliding"
                case_names = type + "_" + amp + "deg_0Hz";
            case "freestream"
                case_names = position_independent_cases();
            otherwise
                error("Unknown PIV subtraction case: %s", obj.PIV_sub_case);
        end

        % look in every data root (first match wins)
        time_avg_dir = obj.PIV_path + "time_avg\";
        for r = 1:numel(obj.data_roots)
            root_time_dir = processed_results_dir(obj.data_roots(r)) + "time_avg\";
            for k = 1:length(case_names)
                file_path = root_time_dir + case_names(k) + "_time_avg.mat";
                secondary_file_path = root_time_dir + case_names(k) + "_time_avg_integral.mat";
                if isfile(file_path) || isfile(secondary_file_path)
                    return
                end
            end
        end

        error("phaseAvg_UI:PIVSubNotFound",...
            "No %s subtraction case found for %s at %s deg. Looked for:\n  %s",...
            obj.PIV_sub_case, type, amp,...
            strjoin(time_avg_dir + case_names + "_time_avg.mat", "\n  "));
    end

    % Load cell row(s) and quantity for a load cell variable: rows of the
    % processed data are [Fx Fy Fz Mx My Mz; home; voltage; current]
    function [idx, quantity] = get_load_cell_var_row(~, var_name)
        switch string(var_name)
            case "LC_drag"
                idx = 1; quantity = "drag";
            case "LC_lift"
                idx = 3; quantity = "lift";
            case "LC_pitch"
                idx = 5; quantity = "pitch";
            case "LC_volt"
                idx = 8; quantity = "voltage";
            case "LC_cur"
                idx = 9; quantity = "current";
            case "LC_power"
                idx = [8 9]; quantity = "electric power";
            otherwise
                error("phaseAvg_UI:unknownLoadCellVar", "Unknown load cell variable %s", var_name)
        end
    end

    % Wingbeat-averaged load cell signal for a load cell variable and case,
    % using the Force Data filter. Force Body Sub subtracts the body
    % signal from the forces / moment. Empty if there is no load cell data
    % (e.g. upstream cases). time is the wingbeat phase (t/T) of each
    % sample, taken from the 'frames' saved with the processed load cell
    % data; falls back to a periodic grid (0:n-1)/n if frames wasn't saved.
    % signal_std is the standard deviation across wingbeats at each sample
    % (wingbeat_std_forces*); empty if it wasn't saved or can't be formed
    % (electric power: V and I are correlated, so their per-row SDs don't
    % give the SD of V*I).
    function [signal, time, signal_std] = get_load_cell_var_signal(obj, var_name, type, amp, freq)
        signal = [];
        time = [];
        signal_std = [];
        if contains(type, "UP")
            disp("No load cell data for upstream case " + type)
            return
        end
        [idx, quantity] = obj.get_load_cell_var_row(var_name);
        var_name_F = obj.load_cell_force_var;

        try
            [signal, time, signal_std] = get_force(obj.get_force_path(type), type, amp, freq, idx, var_name_F);
        catch ME
            if ~startsWith(ME.identifier, "get_force:")
                rethrow(ME)
            end
            disp(ME.message + " - not plotted")
            signal = [];
            time = [];
            signal_std = [];
            return
        end
        if quantity == "electric power" && size(signal, 1) == 2
            signal = signal(1,:) .* signal(2,:); % V x mA = mW
            signal_std = [];
        end

        if obj.force_sub && ismember(quantity, ["drag", "lift", "pitch"])
            % same-amplitude body case (get_body_force falls back to 20 deg
            % only when there is no body data at this amplitude)
            try
                body_signal = get_body_force(obj.get_force_path(type), type, amp, freq, idx, var_name_F);
            catch ME
                if ~startsWith(ME.identifier, "get_force:")
                    rethrow(ME)
                end
                disp(ME.message + " - no body case, not plotted")
                signal = [];
                time = [];
                signal_std = [];
                return
            end
            if numel(body_signal) ~= numel(signal)
                % e.g. older files saved with a different number of frames
                body_signal = interp1(linspace(0, 1, numel(body_signal)), double(body_signal(:)'),...
                    linspace(0, 1, numel(signal)), 'pchip');
            end
            signal = signal - reshape(body_signal, size(signal));
            % the body's mean curve is subtracted, a fixed curve, so the
            % wingbeat-to-wingbeat SD is the wing case's, unchanged
        end
        signal = double(signal(:)');
        signal_std = double(signal_std(:)');

        n = length(signal);
        if length(time) ~= n
            time = (0:n-1) / n;
        end
        if length(signal_std) ~= n
            signal_std = [];
        end
    end

    function dual_plot = should_use_separate_y_axes(obj)
        dual_plot = false;
        if length(obj.inds) < 2
            return
        end

        force_indices = arrayfun(@(index) obj.is_force_like_index(index), obj.inds);
        dual_plot = obj.separate_y_axis_bool || ~all(force_indices);
    end

    function signal = subtract_signal_mean(obj, signal)
        if obj.mean_subtraction_bool && ~isempty(signal)
            signal = signal - mean(signal, "omitnan");
        end
    end

    function ylabs = get_y_axis_labels(obj, dual_plot)
        ylabs = strings(1,2);
        if ~dual_plot
            return
        end

        % variable 1 on the left, the other variables on the right
        ylabs(1) = obj.active_labels(obj.inds(1));
        right_labels = obj.active_labels(obj.inds(2:end));
        if all(right_labels == right_labels(1))
            ylabs(2) = right_labels(1);
        else
            ylabs(2) = "Plot Parameter Values";
        end
        ylabs = obj.get_force_axis_label(ylabs);
        ylabs = obj.get_y_norm_label(ylabs);
    end

    function y_label = get_single_axis_label(obj)
        if ~isempty(obj.inds) && all(arrayfun(@(index) obj.is_force_like_index(index), obj.inds))
            component = obj.get_single_force_component();
            if component == "lift"
                y_label = "Lift Force (N)";
            elseif component == "drag"
                y_label = "Drag Force (N)";
            else
                y_label = "Force (N)";
            end
        else
            y_label = obj.active_labels(obj.inds(1));
        end
        y_label = obj.get_y_norm_label(y_label);
    end

    % Normalize Y-axis: force / moment labels as coefficients (the values
    % are scaled by get_y_norm_factor)
    function labels = get_y_norm_label(obj, labels)
        labels = string(labels);
        if ~obj.y_norm
            return
        end
        labels(ismember(labels, ["Lift (N)", "Lift Force (N)"])) = "Lift Coefficient $C_L$";
        labels(ismember(labels, ["Drag (N)", "Drag Force (N)"])) = "Drag Coefficient $C_D$";
        labels(labels == "Force (N)") = "Force Coefficient";
        labels(labels == "Pitch Moment (N m)") = "Pitch Moment Coefficient $C_M$";
    end

    % Normalize Y-axis: what a variable's curve is divided by. Forces (PIV
    % forces, BA forces, "force: inst", load cell lift / drag) by
    % 1/2 rho U_inf^2 S and the load cell pitch moment by
    % 1/2 rho U_inf^2 S c, with S the area of both wings (2 * calimero_wing_area,
    % Calimero Properties), the case's density (rho_act, or 1.225 if
    % not saved), U_inf = U_act * U its measured speed and c = L the
    % chord. 1 for everything else (flow variables are already
    % dimensionless; kinematics / electrical stay dimensional) and with
    % Normalize Y-axis off. Load cell curves use the STB case's values
    % (same wing, amplitude and frequency).
    function factor = get_y_norm_factor(obj, index, cur_sel)
        factor = 1;
        if ~obj.y_norm
            return
        end
        name = obj.active_names(index);
        is_force = obj.is_force_index(index) || obj.is_inst_index(index) || ...
            ismember(name, ["LC_drag", "LC_lift"]);
        is_moment = name == "LC_pitch";
        if ~is_force && ~is_moment
            return
        end
        try
            case_files = obj.get_phase_avg_case(cur_sel);
            d = stb_load_centre(case_files, "U", "L");
            density = 1.225;
            U_act = 1;
            if stb_has_var(case_files, "rho_act")
                r = stb_load_centre(case_files, "rho_act");
                density = mean(double(r.rho_act(:)), "omitnan");
            end
            if stb_has_var(case_files, "U_act")
                u = stb_load_centre(case_files, "U_act");
                U_act = mean(double(u.U_act(:)), "omitnan");
            end
            U_inf = U_act * d.U;
            factor = 0.5 * density * U_inf^2 * 2 * calimero_wing_area(); % both wings
            if is_moment
                factor = factor * d.L;
            end
        catch err
            disp("Normalize Y-axis: no rho / U / L for " + cur_sel + " (" + err.message + "), " + ...
                name + " left dimensional")
            factor = 1;
        end
    end

    % Normalize X-axis off: wingbeat period (s) of a case, from its
    % measured wingbeat frequency (get_case_wingbeat_freq); 1 with
    % Normalize X-axis on (time stays t/T). Recorded in plot_periods for
    % the axis limits and the stroke labels.
    function T = get_time_scale(obj, cur_sel)
        T = 1;
        if obj.x_norm
            return
        end
        freq = NaN;
        try
            freq = obj.get_case_wingbeat_freq(obj.get_phase_avg_case(cur_sel), cur_sel);
        catch
            [~, ~, freq] = parse_name(cur_sel);
        end
        if ~(isfinite(freq) && freq > 0)
            disp("No wingbeat frequency for " + cur_sel + ": plotted in t/T")
            return
        end
        T = 1 / freq;
        obj.plot_periods(end+1) = T;
    end

    function label = get_time_axis_label(obj)
        if obj.x_norm
            label = "Time over Wingbeat Period (t/T)";
        else
            label = "Time (s)";
        end
    end

    % x-axis limits: one wingbeat, the longest period plotted in seconds
    function x_max = get_time_axis_max(obj)
        x_max = 1;
        if ~obj.x_norm && ~isempty(obj.plot_periods)
            x_max = max(obj.plot_periods);
        end
    end

    function colors = get_default_selection_colors(~, num_selections)
        palette = ["#0072B2"; "#D55E00"; "#009E73"; "#CC79A7";...
                   "#56B4E9"; "#E69F00"; "#F0E442"; "#000000";...
                   "#332288"; "#88CCEE"; "#44AA99"; "#117733";...
                   "#999933"; "#DDCC77"; "#CC6677"; "#882255";...
                   "#AA4499"; "#DDDDDD"];

        if num_selections == 0
            colors = strings(0, 1);
            return
        end

        repeat_count = ceil(num_selections / length(palette));
        colors = repmat(palette, repeat_count, 1);
        colors = colors(1:num_selections);
    end

    % Colours for a selection that holds the same case (type, amplitude,
    % frequency and processing variant) at several downstream positions:
    % each such case gets one ColorBrewer single-hue sequential scheme
    % (colorbrewer2.org, 9-class), its positions shades of it from light
    % (upstream, x1) to dark (downstream, x5). Single-hue ramps differ in
    % lightness, so they stay distinct for colour-blind viewers; the
    % palest classes are skipped so every line shows on white. Cases at one
    % position only get the scheme's mid-dark shade. Returns hex strings
    % (one per selection) or strings(0, 1) when no case is repeated across
    % positions (the usual colours apply then).
    function colors = get_position_shade_colors(~, selection)
        colors = strings(0, 1);
        selection = string(selection(:));
        n_sel = numel(selection);
        if n_sel < 2
            return
        end

        % group key: the name without its position prefix (x1_ ... x5_,
        % MPS_, UP_one_, UP_two_); position rank for the shade order
        keys = strings(n_sel, 1);
        rank = zeros(n_sel, 1);
        has_pos = false(n_sel, 1);
        for i = 1:n_sel
            prefix = get_downstream_prefix(selection(i), true);
            has_pos(i) = strlength(prefix) > 0;
            keys(i) = extractAfter(selection(i), strlength(prefix));
            pos = erase(prefix, "_");
            if startsWith(pos, "x")
                rank(i) = str2double(extractAfter(pos, 1));
            elseif pos == "UP_two"
                rank(i) = -2;
            elseif pos == "UP_one"
                rank(i) = -1;
            elseif pos == "MPS"
                rank(i) = 100;
            end
        end
        [uniq_keys, ~, grp] = unique(keys, "stable");
        counts = accumarray(grp, 1);
        if ~any(counts > 1 & accumarray(grp, double(has_pos)) > 1)
            return % no case repeated across positions
        end

        % ColorBrewer 9-class single-hue sequential schemes, light -> dark,
        % in the order cases use them (blue / orange first: the most
        % distinct pair for every kind of colour blindness)
        schemes = {
            ["#f7fbff" "#deebf7" "#c6dbef" "#9ecae1" "#6baed6" "#4292c6" "#2171b5" "#08519c" "#08306b"] % Blues
            ["#fff5eb" "#fee6ce" "#fdd0a2" "#fdae6b" "#fd8d3c" "#f16913" "#d94801" "#a63603" "#7f2704"] % Oranges
            ["#fcfbfd" "#efedf5" "#dadaeb" "#bcbddc" "#9e9ac8" "#807dba" "#6a51a3" "#54278f" "#3f007d"] % Purples
            ["#f7fcf5" "#e5f5e0" "#c7e9c0" "#a1d99b" "#74c476" "#41ab5d" "#238b45" "#006d2c" "#00441b"] % Greens
            ["#ffffff" "#f0f0f0" "#d9d9d9" "#bdbdbd" "#969696" "#737373" "#525252" "#252525" "#000000"] % Greys
            ["#fff5f0" "#fee0d2" "#fcbba1" "#fc9272" "#fb6a4a" "#ef3b2c" "#cb181d" "#a50f15" "#67000d"] % Reds
            };

        colors = strings(n_sel, 1);
        for g = 1:numel(uniq_keys)
            members = find(grp == g);
            [~, order] = sort(rank(members));
            members = members(order);
            scheme = schemes{mod(g - 1, numel(schemes)) + 1};
            n = numel(members);
            % classes 4-9 (1-based) of the scheme: classes 1-3 are too pale
            % to read on white. 1 shade: class 7; 2: 5 and 8.
            if n == 1
                cls = 7;
            elseif n == 2
                cls = [5 8];
            else
                cls = linspace(4, 9, n);
            end
            rgb = zeros(numel(scheme), 3);
            for c = 1:numel(scheme)
                h = char(scheme(c));
                rgb(c, :) = [hex2dec(h(2:3)), hex2dec(h(4:5)), hex2dec(h(6:7))];
            end
            % more than 6 positions: between classes, interpolated
            shades = interp1(1:numel(scheme), rgb, cls(:));
            for k = 1:n
                v = round(shades(k, :));
                colors(members(k)) = sprintf("#%02x%02x%02x", v(1), v(2), v(3));
            end
        end
    end

    function color = get_curve_color(obj, cur_sel, color_params, index)
        color = [0 0 0];

        % single case, several variables: one colour per variable
        if nargin >= 4 && isfield(color_params, 'by_variable') && color_params.by_variable
            var_pos = find(obj.inds == index, 1);
            if ~isempty(var_pos)
                color = obj.hex_to_rgb(color_params.variable_colors(var_pos));
                return
            end
        end

        if color_params.use_selection_colors && isfield(color_params, 'selection_names') && isfield(color_params, 'selection_colors')
            selection_idx = find(color_params.selection_names == string(cur_sel), 1);
            if ~isempty(selection_idx)
                color = obj.hex_to_rgb(color_params.selection_colors(selection_idx));
                return
            end
        end

        [amp, ~, freq] = parse_name(cur_sel);
        freq_idx = find(color_params.uniq_freqs == freq, 1);
        amp_idx = find(color_params.uniq_amps == amp, 1);

        if ~isempty(freq_idx) && ~isempty(amp_idx) &&...
           freq_idx <= size(color_params.colors, 1) &&...
           amp_idx <= size(color_params.colors, 2)
            color = obj.hex_to_rgb(color_params.colors(freq_idx, amp_idx));
        end
    end

    % Shaded region from var - sd to var + sd in a lighter version of the
    % curve colour. Opaque, so it is sent to the back of the axes: every
    % curve's line then stays visible above every band. Not in the legend.
    function band = draw_std_band(obj, ax, time, var, sd, original_color)
        time = time(:)';
        var = var(:)';
        sd = sd(:)';
        lower_vals = var - sd;
        upper_vals = var + sd;

        xconf = [time, time(end:-1:1)];
        yconf = [upper_vals, lower_vals(end:-1:1)];

        band = fill(ax, xconf, yconf, obj.get_light_color(original_color));
        % out of the legend, but not a hidden handle: hidden handles are
        % left out of ax.Children, which order_std_bands reorders
        band.Annotation.LegendInformation.IconDisplayStyle = 'off';
        band.EdgeColor = 'none';
        band.Tag = 'std_band';
        band.UserData = mean(2 * abs(sd), 'omitnan'); % width, for order_std_bands
        uistack(band, 'bottom');
    end

    % Overlapping bands are opaque, so a narrow one drawn before a wide
    % one would vanish behind it. Restack them all behind the curves by
    % width: the widest at the very back, the narrowest just under the
    % curves (each y-axis side of a dual plot on its own).
    function order_std_bands(~, ax, dual_plot)
        if isempty(ax) || ~isgraphics(ax)
            return
        end
        % draw in child order: with the default 'depth' sorting, coplanar
        % patches in a 2-D view are not reliably drawn in child order
        ax.SortMethod = 'childorder';
        sides = "left";
        if dual_plot
            sides = ["left", "right"];
        end
        for side = sides
            if dual_plot
                yyaxis(ax, side)
            end
            kids = ax.Children;
            is_band = strcmp(get(kids, 'Tag'), 'std_band');
            if nnz(is_band) < 2
                continue
            end
            bands = kids(is_band);
            widths = zeros(numel(bands), 1);
            for k = 1:numel(bands)
                w = double(bands(k).UserData);
                if isscalar(w) && isfinite(w), widths(k) = w; end
            end
            [widths, order] = sort(widths, 'ascend');   % narrowest first = nearest the curves
            % Children(1) is drawn last (on top): curves etc. first, then
            % the bands narrow to wide, so the widest is at the very back
            ax.Children = [kids(~is_band); bands(order)];
            disp("SD bands stacked narrow over wide (mean widths " + ...
                strjoin(compose("%.4g", widths'), ", ") + ")")
        end
        if dual_plot
            yyaxis(ax, 'left')
        end
    end

    % Linearly interpolate between the original colour and white
    function lighter_color = get_light_color(obj, original_color)
        if isstring(original_color) || ischar(original_color)
            original_color = obj.hex_to_rgb(original_color);
        end
        fade_amount = 0.7; % 0 = no change, 1 = completely white
        white = [1, 1, 1];
        lighter_color = (1 - fade_amount) * original_color + fade_amount * white;
    end

    function rgb = hex_to_rgb(~, hex_color)
        hex_color = char(hex_color);
        if startsWith(hex_color, '#')
            hex_color = hex_color(2:end);
        end

        rgb = [hex2dec(hex_color(1:2)),...
               hex2dec(hex_color(3:4)),...
               hex2dec(hex_color(5:6))] / 255;
    end

    % update plot after user changes selected variables
    function update_plot(obj, plot_panel)
        % new update for stb_load_centre: when the cache is full it may
        % remove data from earlier updates, not this one's
        stb_load_centre("new_pass");
        obj.inst_diag_printed = strings(0);
        obj.plot_periods = [];
        % phase-averaged reference curves already drawn under "force: inst"
        % curves (one per case; x*w_y's has its mean removed)
        plotted_inst_refs = strings(0);
        fignew = figure('Visible', 'off');
        ax_target = axes('Parent', fignew);
        delete(plot_panel.Children)
        disp("-------------")

        % ----------------------------------------
        % ------------- Color Setup --------------
        % ----------------------------------------
        cur_selections = cell(length(obj.selection),3);
        for i = 1:length(obj.selection)
            cur_sel = obj.selection(i);
            [amp, type, freq] = parse_name(cur_sel);
    
            % Add to list of amplitudes and frequencies
            cur_selections{i,1} = type;
            cur_selections{i,2} = amp;
            cur_selections{i,3} = freq;
        end

        if isempty(obj.selection)
            uniq_types = strings(0);
            uniq_amps = [];
            uniq_freqs = [];
            colors = strings(0);
            use_selection_colors = false;
        else
            selection_types = string(cur_selections(:,1));
            selection_amps = cell2mat(cur_selections(:,2));
            selection_freqs = cell2mat(cur_selections(:,3));
            uniq_types = unique(selection_types);
            uniq_amps = unique(selection_amps);
            uniq_freqs = unique(selection_freqs);
            case_color_keys = selection_types + "_" + string(selection_amps) + "deg_" +...
                              string(selection_freqs) + "Hz";
            use_selection_colors = length(uniq_types) > 1 ||...
                                   length(unique(case_color_keys)) < length(obj.selection);
            if use_selection_colors
                colors = strings(0);
            else
                colors = getColors(1,...
                                   length(uniq_amps),...
                                   length(uniq_freqs),...
                                   length(obj.selection));
            end
        end

        selection_colors = obj.get_default_selection_colors(length(obj.selection));
        % Same case at several downstream positions: shades of one hue
        % per case, ordered by position (get_position_shade_colors)
        shade_colors = obj.get_position_shade_colors(obj.selection);
        if ~isempty(shade_colors)
            selection_colors = shade_colors;
            use_selection_colors = true;
        end
        color_params.uniq_freqs = uniq_freqs;
        color_params.uniq_amps = uniq_amps;
        color_params.colors = colors;
        color_params.use_selection_colors = use_selection_colors;
        color_params.selection_names = string(obj.selection);
        color_params.selection_colors = selection_colors;
        % One case: the variables are told apart by colour (no markers).
        % Several cases: markers (Markers On) also mark the variable.
        color_params.single_case = length(obj.selection) <= 1;
        % Styling: whatever varies on its own is told apart by colour alone
        % (cases, or variables of one case). When cases AND variables both
        % vary, colour shows the variable (the same colour as in a single-
        % case plot) and line style the case (get_case_line_style).
        color_params.by_variable = length(obj.inds) > 1;
        color_params.case_line_styles = ~color_params.single_case && length(obj.inds) > 1;
        if color_params.case_line_styles && length(obj.selection) > numel(obj.CASE_LINE_STYLES)
            disp("More than " + numel(obj.CASE_LINE_STYLES) + " cases with several variables: line styles repeat")
        end
        color_params.variable_colors = obj.get_default_selection_colors(length(obj.inds));

        align_plot_bool = obj.align_bool &&...
                          ~isempty(obj.inds) &&...
                          ~isempty(obj.selection);
        aligned_curves = struct('val', {}, 'time', {}, 'index', {},...
                                'plot_idx', {}, 'cur_sel', {},...
                                'legend_entry', {}, 'line_style', {},...
                                'marker', {}, 'y_axis', {}, 'std', {});

        % ----------------------------------------

        dual_plot = obj.should_use_separate_y_axes();
        ylabs = obj.get_y_axis_labels(dual_plot);

        ax = axes(plot_panel);
        hold(ax, 'on');
        hold(ax_target, 'on');

        % Load cell variables depend only on the load cell file, not on
        % the downstream position or the PIV data version, so each is
        % drawn once per load cell file (e.g. x2 / x3 / x4 of the same
        % wing, amplitude and frequency share one curve)
        plotted_lc_vars = strings(0);

        % Stroke reversals (Label Stroke and the stroke order), and the
        % stroke order shift (fraction of a wingbeat) applied to every curve
        t_top = [];
        t_bottom = [];
        reorder = obj.conv_shift && obj.stroke_order ~= "UDU";
        % load cell curves are lined up on these reversals from their own
        % wing position (get_load_cell_stroke_shift)
        has_lc = any(arrayfun(@(index) obj.is_load_cell_index(index), obj.inds));
        if obj.conv_shift && (obj.label_stroke || reorder || has_lc) && ~isempty(obj.selection)
            [t_top, t_bottom] = obj.get_stroke_reversals();
        end
        flip_frac = 0;
        if reorder
            flip_frac = obj.get_stroke_shift_frac(t_top, t_bottom);
        end

        for j = 1:length(obj.inds)
            index = obj.inds(j);
        for i = 1:length(obj.selection)
            cur_sel = obj.selection(i);

            [amp, type, freq] = parse_name(cur_sel);

            % Load cell variable: measured at the robot, so no convection
            % or bin-phase correction; one curve per case
            if obj.is_load_cell_index(index)
                lc_key = obj.get_load_cell_key(index, type, amp, freq);
                if ismember(lc_key, plotted_lc_vars)
                    continue
                end
                % shared by several selected cases: label it without the
                % downstream position (and PIV version) of the first one
                lc_legend = "";
                num_sharing = sum(arrayfun(@(sel) obj.shares_load_cell_key(sel, index, lc_key), obj.selection));
                if num_sharing > 1
                    lc_legend = obj.get_load_cell_legend_entry(amp, freq, index);
                end
                [var, time, var_std] = obj.get_load_cell_var_signal(obj.active_names(index), type, amp, freq);
                if isempty(var)
                    continue
                end
                % Normalize Y-axis: coefficient (1 for other variables)
                y_factor = obj.get_y_norm_factor(index, cur_sel);
                var = var / y_factor;
                var_std = var_std / y_factor;
                if ~obj.std_band
                    var_std = [];
                elseif isempty(var_std)
                    disp("No wingbeat SD for " + obj.active_names(index) + " (" + cur_sel + "), no band plotted")
                end
                plotted_lc_vars(end+1) = lc_key;
                % stroke order, with the curve's own stroke reversals (from
                % the wing position in its load cell file) lined up on the
                % labeled ones
                lc_shift = flip_frac;
                if obj.conv_shift && ~isempty(t_top)
                    lc_shift = obj.get_load_cell_stroke_shift(type, amp, freq, t_top, t_bottom, flip_frac);
                end
                var = circshift(var, round(lc_shift * length(var)));
                if ~isempty(var_std)
                    var_std = circshift(var_std, round(lc_shift * length(var_std)));
                end
                var = obj.subtract_signal_mean(var); % SD unchanged by a constant offset
                % time: saved wingbeat phase (frames) of each sample; the
                % circshift above moves the signal along this fixed grid

                if align_plot_bool
                    aligned_curves(end+1) = struct(...
                        'val', var,...
                        'time', time,...
                        'index', index,...
                        'plot_idx', j,...
                        'cur_sel', cur_sel,...
                        'legend_entry', obj.get_aligned_legend_entry(cur_sel, index),...
                        'line_style', "",...
                        'marker', "",...
                        'y_axis', "",...
                        'std', var_std);
                    if strlength(lc_legend) > 0
                        aligned_curves(end).legend_entry = lc_legend;
                    end
                end

                if ~align_plot_bool
                    lc_options = struct('std', var_std, 'legend_entry', lc_legend);
                    obj.plot_data(ax, ax_target, time, var, index, dual_plot, j, cur_sel, color_params, ylabs, lc_options);
                end
                continue
            end

            case_files = obj.get_phase_avg_case(cur_sel);

            % Time-resolved lift ("force: inst"): one curve per fully
            % resolved wingbeat, not averaged, with the phase-averaged
            % w_x & w_y curve drawn over them for comparison. Same phase
            % shifts as the phase-averaged PIV curves below.
            if obj.is_inst_index(index)
                inst_name = obj.active_names(index);
                % rate-only curves (x*w_y, x*w_y (tilt)) carry no mean
                is_rate_only = ismember(inst_name, ["inst_lift.vortY", "inst_lift.vortY_tilt"]);
                [V, inst_time, ref] = obj.get_inst_lift(case_files, cur_sel, inst_name);
                if isempty(V)
                    continue
                end
                if obj.PIV_sub && ~is_rate_only % no 0 Hz omega_y term
                    body = obj.get_body_lift_vortX(type, amp, cur_sel);
                    if ~isempty(body)
                        V = V - body;
                        if ~isempty(ref), ref = ref - body; end
                    end
                end
                % Normalize Y-axis: lift coefficient
                y_factor = obj.get_y_norm_factor(index, cur_sel);
                V = V / y_factor;
                ref = ref / y_factor;
                ref_label = "phase avg $\omega_x$ \& $\omega_y$";
                if is_rate_only && ~isempty(ref)
                    % x*w_y carries no mean: compare the shapes
                    ref = ref - mean(ref, "omitnan");
                    ref_label = ref_label + " (mean removed)";
                end
                n_pts = size(V, 1);
                kin = stb_load(case_files, "phase_avg_speed");
                freq_cor = mean(kin.phase_avg_speed);
                shift_pts = round(flip_frac * n_pts);
                if obj.conv_shift
                    dist = obj.get_downstream_dist(type);
                    if ~isnan(dist)
                        shift_pts = shift_pts - round(dist / obj.conv_speed * freq_cor * n_pts);
                    end
                end
                phase_offset = old_flapper_compat("phase_offset", type, amp, freq);
                shift_pts = shift_pts + round(phase_offset * n_pts);
                V = circshift(V, shift_pts, 1);
                if ~isempty(ref), ref = circshift(ref(:), shift_pts); end
                V = obj.subtract_signal_mean(V);
                ref = obj.subtract_signal_mean(ref);
                ref_key = string(cur_sel) + "|" + string(is_rate_only);
                if ismember(ref_key, plotted_inst_refs)
                    ref = [];
                elseif ~isempty(ref)
                    plotted_inst_refs(end+1) = ref_key;
                end
                if align_plot_bool
                    disp("Align: " + inst_name + " curves are not aligned (one curve per wingbeat)")
                end
                obj.plot_inst_data(ax, ax_target, inst_time, V, ref, ref_label, index, dual_plot, j, ...
                    cur_sel, color_params, ylabs);
                continue
            end

            var_name = obj.active_names(index);
            % frame-to-frame SD within each bin, BA forces only
            var_std = [];

            % BA forces are per-frame forces averaged in processing, so they
            % are always loaded, never calculated live from the averaged field
            is_ba_var = obj.is_ba_force_name(var_name);
            if var_name == "lift.vortXY"
                % fitted through the value (y*w_x) and the w_y rate of each
                % bin (stored or Live Calculate, as the other forces)
                var = obj.get_vortXY_lift(case_files, cur_sel);
                if isempty(var)
                    continue
                end
            elseif obj.is_force_index(index) && obj.calc_bool && ...
                    ~ismember(var_name, obj.stored_only_force_names) && ~is_ba_var
                avg_type = 1;
                norm_bool = false;
                % Compute forces from flow field live
                [var, err] = get_PIV_force(case_files, cur_sel, var_name, avg_type, norm_bool, default_trim_bounds());
            else
                % skip cases whose processed file doesn't hold the variable
                % (e.g. old flapper cases processed with older code)
                stored_file = case_files;
                % velocity gradient planar averages not in the _integral
                % file (older processing): computed from the main file
                live_grad = ~obj.file_has_var(stored_file, var_name) && ...
                    obj.is_gradient_var(var_name) && ...
                    obj.file_has_var(case_files, erase(var_name, "_avg") + "_phase_avg");
                % same for the vorticity transport terms (e.g. wy_stretch)
                live_transport = ~obj.file_has_var(stored_file, var_name) && ...
                    obj.can_compute_transport_term(case_files, var_name);
                % and the frozen-flow forces / planar averages (lift_ff,
                % drag_ff, *_ff_avg)
                live_ff = ~obj.file_has_var(stored_file, var_name) && ...
                    obj.can_compute_frozen_var(case_files, var_name);
                % Q_x centroid not in the _integral file (older
                % processing): computed from the saved Q_x
                live_qx = ~obj.file_has_var(stored_file, var_name) && ...
                    ismember(var_name, ["Qxcomp_y", "Qxcomp_z"]) && ...
                    obj.file_has_var(case_files, "Qx");
                if ~live_grad && ~live_transport && ~live_ff && ~live_qx && ~obj.file_has_var(stored_file, var_name)
                    disp(var_name + " not saved for " + cur_sel + " (older processing) - not plotted")
                    continue
                end
                vars = {"L","U"};
                d2 = stb_load(case_files, vars{:});
                if is_ba_var
                    if contains(var_name, ".")
                        abbrv_name = extractBefore(var_name, ".");
                        d2 = stb_load(case_files, abbrv_name);
                    else
                        d2 = stb_load(case_files, var_name);
                    end
                    var = eval("d2." + var_name);
                    if obj.std_band && var_name == "lift_before_avg.vortY_tilt"
                        % time integral of the bin-averaged per-frame rate:
                        % a per-frame SD has no meaning for it
                        disp("BA: x*w_y (tilt) is the time integral of the per-frame rate - no SD band")
                    elseif obj.std_band
                        var_std = obj.get_ba_force_std(case_files, var_name, numel(var), cur_sel);
                        if obj.is_HR_selection(cur_sel)
                            obj.has_hr_residual_std(case_files, cur_sel); % note if it's the older bin SD
                        end
                    end
                else
                if live_grad
                    d1 = struct(char(var_name), obj.get_gradient_planar_avg(case_files, var_name));
                elseif live_transport
                    d1 = struct(char(var_name), obj.get_transport_term(case_files, var_name));
                elseif live_ff
                    d1 = obj.get_frozen_var(case_files, cur_sel, var_name);
                elseif live_qx
                    d1 = struct(char(var_name), get_Q_centroid(case_files, case_files, var_name, default_trim_bounds()));
                elseif contains(var_name, ".")
                    abbrv_name = extractBefore(var_name, ".");
                    d1 = stb_load(case_files, abbrv_name);
                else
                    d1 = stb_load(case_files, var_name);
                end

                var = eval("d1." + var_name);
        
                % Combine by converting to cell arrays of names/values and back to struct
                d = cell2struct([struct2cell(d1); struct2cell(d2)], [fieldnames(d1); fieldnames(d2)], 1);

                end
                % TEMP CODE TO NORMALIZE SPEEDS
                % var = var / mean(var);

                % omega_x centroid: drop bins where the net omega_x is
                % near zero (ratio blows up there); shows as gaps
                if ismember(var_name, ["wx_y", "wx_z"])
                    dv = stb_load(case_files, "vortX_avg");
                    var = mask_vortex_centroid(var, dv.vortX_avg, cur_sel);
                end
            end

            % Field-based force curves (y*w_x, drag terms): the band is
            % the per-frame scatter of the matching BA force
            % (*_before_std), the same quantity for every method:
            %   binned: frame-to-frame SD within each bin (= the BA band)
            %   HR:     SD of the frames about the fitted curve (residuals)
            %   HRPP:   the particle fit has no per-frame forces, so the
            %           residual SD of the same case's HR file (same frames,
            %           same kind of fit), else its binned SD
            %           (get_hrpp_frame_std); without either, the saved
            %           curve SE below as before
            if obj.std_band && isempty(var_std) && ...
                    index <= length(obj.force_var_types) && ismember(var_name, obj.HR_BAND_FORCE_NAMES)
                if contains(var_name, ".")
                    ba_name = regexprep(var_name, '\.', '_before_avg.', 'once');   % lift.vortX -> lift_before_avg.vortX
                else
                    ba_name = var_name + "_before_avg";                           % lift_vel -> lift_vel_before_avg
                end
                if obj.is_particle_hr_selection(cur_sel)
                    if obj.hrpp_err_method == "frame_sd"
                        var_std = obj.get_hrpp_frame_std(cur_sel, ba_name, numel(var));
                    end
                elseif obj.is_HR_selection(cur_sel)
                    if obj.has_hr_residual_std(case_files, cur_sel)
                        var_std = obj.get_ba_force_std(case_files, ba_name, numel(var), cur_sel);
                    end
                else
                    var_std = obj.get_ba_force_std(case_files, ba_name, numel(var), cur_sel);
                end
            end

            % particle harmonic-regression cases (e.g. _particle_pool_hr20):
            % 95% band on the curve from its saved standard error
            % (hr_curve_uncertainty, phase-dependent noise and the fit's
            % leverage)
            % x*w_y (lift.vortY) is the time integral of the w_y rate: its
            % errors add up into slow drifts that the harmonic curve
            % follows, so its residuals are near zero whatever the noise
            % and the residual SE says nothing. It has no per-frame value
            % either, so its only band is the frame-scatter SE (any
            % method), none if that isn't saved.
            is_integrated = ismember(var_name, ["lift.vortY", "lift.vortY_edge", "lift.vortY_tilt"]);
            if obj.std_band && isempty(var_std) && obj.is_particle_hr_selection(cur_sel) && ...
                    var_name ~= "lift.vortXY" % no saved band for the fitted curve
                if obj.hrpp_err_method == "se_frames" || is_integrated
                    var_std = obj.get_hr_curve_band(case_files, var_name, numel(var), cur_sel, "_hr_se_frames");
                    if is_integrated && isempty(var_std)
                        disp("No frame-scatter SE of " + var_name + " for " + cur_sel + ...
                            " - no band (the residual SE of a time integral is meaningless). Reprocess the " + ...
                            "binned phase average, then the particle integrals (reuse_fit = true)")
                    elseif is_integrated && obj.hrpp_err_method ~= "se_frames"
                        disp(var_name + " band for " + cur_sel + ": 95% frame-scatter SE of the curve " + ...
                            "(no per-frame value or valid residual SE), not the same quantity as a per-frame SD band")
                    end
                end
                if isempty(var_std) && ~is_integrated
                    var_std = obj.get_hr_curve_band(case_files, var_name, numel(var), cur_sel, "_hr_se");
                end
            end
            
            % vars_kin = {"phase_avg_pos", "phase_avg_speed", "phase_avg_acc"};
            vars_kin = {"phase_avg_speed", "phase_avg_wing_pos",...
                "phase_avg_wing_speed", "phase_avg_wing_acc", "u_avg"};
            kin = stb_load(case_files, vars_kin{:});
            phase_avg_speed = kin.phase_avg_speed;
            phase_avg_wing_pos = kin.phase_avg_wing_pos;
            phase_avg_wing_speed = kin.phase_avg_wing_speed;
            phase_avg_wing_acc = kin.phase_avg_wing_acc;
            if isfield(kin, "u_avg"), u_avg = kin.u_avg; end %#ok<NASGU>
            freq_cor = mean(phase_avg_speed);
            % added_mass = get_added_mass(phase_avg_pos, phase_avg_speed, phase_avg_acc);
            added_mass = get_added_mass(phase_avg_wing_pos, phase_avg_wing_speed, phase_avg_wing_acc);

            if obj.is_force_index(index) && obj.PIV_sub
                % w_x & w_y takes its mean from y*w_x: subtract that
                sub_name = var_name;
                if var_name == "lift.vortXY"
                    sub_name = "lift.vortX";
                end
                [file_path_t, secondary_file_path_t] = obj.get_PIV_sub_file_paths(type, amp);

                if ~ismember(sub_name, ["lift.vortY", "lift.vortY_edge", "lift_ff.vortY", "lift_ff.vortY_edge", ...
                        "lift_before_avg.vortY", "lift_before_avg.vortY_edge", ...
                        "lift.vortY_tilt", "lift_before_avg.vortY_tilt"]) % no 0 Hz omega_y term
                if obj.calc_bool && ~ismember(sub_name, obj.stored_only_force_names) && ~is_ba_var
                    % Compute aerodynamic forces
                    norm_bool = false;
                    [bod_var, bod_err] = get_PIV_force(file_path_t, "", sub_name, 0, norm_bool, default_trim_bounds());
                    var = var - bod_var;
                elseif startsWith(sub_name, ["lift_ff", "drag_ff"]) && ...
                        ~obj.file_has_var(secondary_file_path_t, sub_name)
                    % frozen-flow force of a time average processed before
                    % it was added: computed live (zero frozen d/dx)
                    norm_bool = false;
                    try
                        [bod_var, ~] = get_PIV_force(file_path_t, "", sub_name, 0, norm_bool, default_trim_bounds());
                        var = var - bod_var;
                    catch err
                        disp("No " + obj.PIV_sub_case + " subtraction for " + sub_name + ...
                            " (" + cur_sel + "): " + err.message)
                    end
                else
                    % BA forces are in the main file (time_avg_STB), the
                    % rest in the _integral file (calc_secondary_vals_time)
                    if is_ba_var
                        sub_file = file_path_t;
                    else
                        sub_file = secondary_file_path_t;
                    end
                    if ~obj.file_has_var(sub_file, sub_name)
                        msg = sub_name + " not saved for the " + obj.PIV_sub_case +...
                            " subtraction case of " + cur_sel + " (older processing) - not plotted";
                        if ismember(sub_name, obj.stored_only_force_names)
                            msg = msg + ". Rerun time_avg_STB on that case for the extrapolated forces";
                        end
                        disp(msg)
                        continue
                    end
                    if contains(sub_name, ".")
                        abbrv_name = extractBefore(sub_name, ".");
                        d2 = stb_load(sub_file, abbrv_name);
                    else
                        d2 = stb_load(sub_file, sub_name);
                    end

                    body_var = eval("d2." + sub_name);
                    var = var - body_var;
                end
                end
            end

            % Normalize Y-axis: force coefficient (1 for other variables).
            % Forces are in N here (calculated live without normalizing, or
            % stored), with the PIV Body Sub case already subtracted
            y_factor = obj.get_y_norm_factor(index, cur_sel);
            var = var / y_factor;
            var_std = var_std / y_factor;

            % Actual phase of each bin (mean phase of its frames, saved as
            % bin_placement in % of a bin width) for imaging-plane curves;
            % zeros = nominal, evenly spaced bins. Shifted with var below.
            placement_pct = zeros(size(var));
            if obj.is_imaging_plane_index(index) && ismember('bin_placement', stb_who(case_files))
                pp = stb_load(case_files, 'bin_placement');
                if numel(pp.bin_placement) == numel(var)
                    placement_pct = reshape(double(pp.bin_placement), size(var));
                    placement_pct(~isfinite(placement_pct)) = 0;
                end
            end

            % Shift data given convection time downstream to target
            % for curves using imaging plane data only (PIV forces and
            % flow variables; kinematics are measured at the robot)
            if obj.is_imaging_plane_index(index) && obj.conv_shift
                dist = obj.get_downstream_dist(type);
                if isnan(dist)
                    disp("No downstream distance defined for " + type + ", not shifted")
                else
                    % speed = mean(-squeeze(u_avg)) * d.U;
                    conv_time = dist / obj.conv_speed;
                    shift = conv_time * freq_cor; % get shift as a portion of a cycle
                    % The plane sees the wake the wing shed one convection time earlier,
                    % so the curve is moved EARLIER by that time (negative circshift) to put
                    % it in the robot's wing phase. (A positive shift added the delay twice:
                    % x2 and x4 then differed by 2*0.378 m / U instead of lining up.)
                    shift_bins = -round(shift*length(var));
                    var = circshift(var, shift_bins);
                    placement_pct = circshift(placement_pct, shift_bins);
                    var_std = circshift(var_std, shift_bins);
                    disp("Shifted " + cur_sel + " by: " + shift_bins + " / " + length(var) + ...
                        " (" + dist + " m downstream)")
                end
            end

            % If first value less than mean value, shift array since we
            % must have started on the other midstroke position
            % if var(1) < min(var) + range(var)/3
            %     var = circshift(var, 0.4*length(var));
            %     disp("Shifted STB curve for " + cur_sel)
            % end

            % old flapper cases without automated homing that started at a
            % different phase (table in old_flapper_compat)
            phase_offset = old_flapper_compat("phase_offset", type, amp, freq);
            if phase_offset ~= 0
                var = circshift(var, round(phase_offset*length(var)));
                placement_pct = circshift(placement_pct, round(phase_offset*length(var)));
                var_std = circshift(var_std, round(phase_offset*length(var)));
                disp("Shifted STB curve for " + cur_sel + " by " + phase_offset + " cycles (old_flapper_compat)")
            end

            % stroke order: all curves (wing phase) shifted together
            flip_bins = round(flip_frac * length(var));
            var = circshift(var, flip_bins);
            placement_pct = circshift(placement_pct, flip_bins);
            var_std = circshift(var_std, flip_bins);

            norm_bool = false;
            if norm_bool
                var = var / max(var);
            end

            var = obj.subtract_signal_mean(var);

            time = 1:length(var);
            time = (time + placement_pct(:)' / 100) / length(var); % actual bin phases
            % a late last bin can sit just past t/T = 1: that is the start
            % of the next wingbeat, so wrap it to the start of this one
            wrapped = time > 1;
            if any(wrapped)
                time(wrapped) = time(wrapped) - 1;
                [time, order] = sort(time);
                var = var(order);
                if ~isempty(var_std)
                    var_std = var_std(order);
                end
            end

            if align_plot_bool
                aligned_curves(end+1) = struct(...
                    'val', var,...
                    'time', time,...
                    'index', index,...
                    'plot_idx', j,...
                    'cur_sel', cur_sel,...
                    'legend_entry', obj.get_aligned_legend_entry(cur_sel, index),...
                    'line_style', "",...
                    'marker', obj.get_piv_force_marker(index),...
                    'y_axis', "",...
                    'std', var_std);
            end

            if ~align_plot_bool
            obj.plot_data(ax, ax_target, time, var, index, dual_plot, j, cur_sel, color_params, ylabs,...
                          struct('std', var_std)); % ylabel_one, ylabel_two
            end
        end
        end

        show_corr = false; % Corr: correlation plotted instead of the curves
        if align_plot_bool && ~isempty(aligned_curves)
        lengths = arrayfun(@(s) length(s.val), aligned_curves, 'UniformOutput', true);
        aligned_curves = aligned_curves(lengths > 0);
        lengths = lengths(lengths > 0);
        if isempty(aligned_curves)
            hold(ax, 'off');
            hold(ax_target, 'off');
            return
        end
        maxLength = min(lengths);
        time_interp = (0:maxLength-1) / maxLength; % periodic phase grid

        % resample data points to have the same number of bins. The signals
        % are periodic in t/T, so pad one wingbeat on either side before
        % interpolating (no extrapolation at the ends of the cycle, works
        % for any phase grid, e.g. (0:n-1)/n or (1:n)/n)
        for i = 1:length(aligned_curves)
            var = aligned_curves(i).val(:)';
            time = mod(aligned_curves(i).time(:)', 1);
            [time, order] = sort(time);
            var = var(order);
            [time, keep] = unique(time);
            var = var(keep);
            time_pad = [time - 1, time, time + 1];
            var_pad = [var, var, var];
            aligned_curves(i).val = interp1(time_pad, var_pad, time_interp, 'pchip');
            if ~isempty(aligned_curves(i).std)
                sd = aligned_curves(i).std(:)';
                sd = sd(order);
                sd = sd(keep);
                aligned_curves(i).std = interp1(time_pad, [sd, sd, sd], time_interp, 'pchip');
            end
            aligned_curves(i).time = time_interp;
        end

        lags = zeros(1,length(aligned_curves)-1);
        corr_curves = struct('corr', {}, 'lags', {});
        for i = 2:length(aligned_curves)
        [aligned_curves(i).val, lags(i-1), corr_curves(i-1).corr, corr_curves(i-1).lags] = ...
            align_signals(aligned_curves(1).val, aligned_curves(i).val);
        if ~isempty(aligned_curves(i).std)
            aligned_curves(i).std = circshift(aligned_curves(i).std, lags(i-1)); % same shift as val
        end
        end

        disp(lags)
        % if lags(1) < lags(2) && lags(1) < 0
        %     lags(2) = lags(2) - length(time_interp);
        % end
        % disp(lags)
        % disp(lags / length(time_interp))
        % disp(lags(2) / lags(1))


        show_corr = obj.corr_bool;
        if show_corr
            [ax, ax_target] = obj.plot_alignment_corr(plot_panel, ax, ax_target, ...
                corr_curves, lags, maxLength, string({aligned_curves.legend_entry}));
        else
        for i = 1:length(aligned_curves)
            plot_options.legend_entry = aligned_curves(i).legend_entry;
            plot_options.line_style = aligned_curves(i).line_style;
            plot_options.marker = aligned_curves(i).marker;
            plot_options.y_axis = aligned_curves(i).y_axis;
            plot_options.std = aligned_curves(i).std;
            obj.plot_data(ax, ax_target, aligned_curves(i).time, aligned_curves(i).val,...
                          aligned_curves(i).index, dual_plot, aligned_curves(i).plot_idx,...
                          aligned_curves(i).cur_sel, color_params, ylabs, plot_options); % ylabel_one, ylabel_two
        end
        end
        end

        % bands stacked by width, narrow over wide, all behind the curves
        % (before the stroke shading, which goes to the very back)
        obj.order_std_bands(ax, dual_plot);
        obj.order_std_bands(ax_target, dual_plot);

        if ~show_corr && obj.conv_shift && obj.label_stroke && ~isempty(obj.selection)
            % reversals move with the stroke order shift (time base (1:N)/N)
            t_top = mod(t_top + flip_frac, 1);
            t_bottom = mod(t_bottom + flip_frac, 1);
            % in seconds: the reversals are phases, scaled by the period
            % (the mean one if the plotted cases' periods differ)
            T_stroke = 1;
            if ~obj.x_norm && ~isempty(obj.plot_periods)
                T_stroke = mean(obj.plot_periods);
                if (max(obj.plot_periods) - min(obj.plot_periods)) > 0.01 * T_stroke
                    disp("Label Stroke: cases with different wingbeat periods, stroke reversals drawn at the mean period (" + ...
                        round(1000 * T_stroke, 1) + " ms); use Normalize X-axis to line them up")
                end
            end
            if ~isempty(t_top)
                obj.draw_stroke_labels(ax, t_top * T_stroke, t_bottom * T_stroke, dual_plot, T_stroke, obj.get_time_axis_max());
                obj.draw_stroke_labels(ax_target, t_top * T_stroke, t_bottom * T_stroke, dual_plot, T_stroke, obj.get_time_axis_max());
            end
        end

        hold(ax, 'off');
        hold(ax_target, 'off');
        if (obj.saveFig)
            filename = "saved_figure.fig";
            % fignew = figure('Visible','off'); % Invisible figure
            % fignew.Position = [500,491,800,600];
            % if (exist("l", "var"))
            %     copyobj([l ax], fignew); % Copy the appropriate axes
            % elseif (exist("cb", "var"))
            %     copyobj([ax cb], fignew); % Copy the appropriate axes
            % else
            %     copyobj(ax, fignew); % Copy the appropriate axes
            % end

            % set(fignew, 'Position', [200 200 800 600])
            set(fignew,'CreateFcn','set(gcf,''Visible'',''on'')'); % Make it visible upon loading
            savefig(fignew,filename);
            delete(fignew);
        end

      
    end

    % Stroke reversal times (t/T) from the phase-averaged wing position:
    % t_top = top of the stroke (upstroke -> downstroke), t_bottom = bottom
    % (downstroke -> upstroke). Uses the first selected case; others are
    % checked and a note printed if their reversals differ noticeably.
    % Kinematics are measured at the robot, so these are in the robot's
    % wing phase, same as the convection-shifted flow curves.
    function [t_top, t_bottom] = get_stroke_reversals(obj)
        t_top = [];
        t_bottom = [];
        for i = 1:length(obj.selection)
            cur_sel = obj.selection(i);
            [amp, type, freq] = parse_name(cur_sel);
            try
                d = stb_load(obj.get_phase_avg_case(cur_sel), "phase_avg_wing_pos");
                wing_pos = d.phase_avg_wing_pos(:)';
            catch
                disp("No wing position for " + cur_sel + ", stroke not labeled from it")
                continue
            end

            % same phase correction applied to the plotted curves
            phase_offset = old_flapper_compat("phase_offset", type, amp, freq);
            if phase_offset ~= 0
                wing_pos = circshift(wing_pos, round(phase_offset*length(wing_pos)));
            end

            % time base matches the plotted curves: (1:N)/N
            N = length(wing_pos);
            [~, i_top] = max(wing_pos);
            [~, i_bottom] = min(wing_pos);
            cur_top = i_top / N;
            cur_bottom = i_bottom / N;

            if isempty(t_top)
                t_top = cur_top;
                t_bottom = cur_bottom;
                disp("Stroke reversals from " + cur_sel + ": top at t/T = " + ...
                    round(t_top, 3) + ", bottom at t/T = " + round(t_bottom, 3))
            else
                phase_diff = @(a, b) abs(mod(a - b + 0.5, 1) - 0.5);
                if phase_diff(cur_top, t_top) > 0.02 || phase_diff(cur_bottom, t_bottom) > 0.02
                    disp("Note: " + cur_sel + " stroke reversals (top " + round(cur_top, 3) + ...
                        ", bottom " + round(cur_bottom, 3) + ") differ from the labeled case")
                end
            end
        end
    end

    % Shift (fraction of a wingbeat) for a load cell curve: its own stroke
    % reversals, from the phase-averaged wing position saved in its load
    % cell file (wingbeat_avg_wing_pos, process_trial), are moved onto the
    % labeled reversals t_top / t_bottom (from the STB wing position) after
    % the stroke order shift flip_frac. The offset is the circular mean of
    % the top and bottom offsets. Load cell phase grid: (0:n-1)/n
    % (wingbeat_transformation). Files processed before the wing position
    % was saved (or upstream / 0 Hz cases): flip_frac, i.e. the load cell
    % phase is taken to match the STB one as before.
    function lc_shift = get_load_cell_stroke_shift(obj, type, amp, freq, t_top, t_bottom, flip_frac)
        lc_shift = flip_frac;
        if contains(type, "UP") || str2double(string(freq)) == 0
            return
        end
        try
            wing_pos = get_force(obj.get_force_path(type), type, amp, freq, 1, "wingbeat_avg_wing_pos");
        catch ME
            if ~startsWith(ME.identifier, "get_force:")
                rethrow(ME)
            end
            disp("No wing position in the load cell file for " + type + " " + amp + " deg " + freq + ...
                " Hz (reprocess with process_trial): load cell phase taken as the STB one")
            return
        end
        wing_pos = double(wing_pos(:)');
        n = numel(wing_pos);
        [~, i_top] = max(wing_pos);
        [~, i_bottom] = min(wing_pos);
        lc_top = (i_top - 1) / n;
        lc_bottom = (i_bottom - 1) / n;

        wrap = @(x) mod(x + 0.5, 1) - 0.5; % to (-0.5, 0.5]
        d_top = wrap(t_top - lc_top);
        d_bottom = d_top + wrap(t_bottom - lc_bottom - d_top); % same branch as d_top
        offset = (d_top + d_bottom) / 2;
        lc_shift = mod(offset + flip_frac, 1);
        disp(sprintf("Load cell %s %s deg %s Hz: reversals top %.3f, bottom %.3f (STB %.3f, %.3f), shifted %+.3f wingbeat to line up", ...
            type, string(amp), string(freq), lc_top, lc_bottom, t_top, t_bottom, wrap(offset)))
    end

    % Stroke order: fraction of a wingbeat to shift every curve by, from
    % the stroke reversals (downstroke: top -> bottom, upstroke: bottom ->
    % top; the strokes differ in length). Time base (1:N)/N, a reversal at
    % t lands at mod(t + frac, 1).
    %   UDU: 0 (downstroke centred, as with the convection shift alone)
    %   DUD: the middle of the upstroke moves to where the middle of the
    %        downstroke is in UDU
    %   DU : the top of the stroke moves to t/T = 0 (downstroke first)
    %   UD : the bottom of the stroke moves to t/T = 0 (upstroke first)
    % Without the wing position the strokes are taken as equal with the
    % downstroke centred (top at 0.25, bottom at 0.75).
    function frac = get_stroke_shift_frac(obj, t_top, t_bottom)
        if isempty(t_top)
            t_top = 0.25;
            t_bottom = 0.75;
            disp("No wing position, stroke order " + obj.stroke_order + " assuming equal strokes")
        end
        down_len = mod(t_bottom - t_top, 1);
        switch obj.stroke_order
            case "DUD"
                down_mid = t_top + down_len / 2;
                up_mid = t_bottom + (1 - down_len) / 2;
                frac = mod(down_mid - up_mid, 1);
            case "DU"
                frac = mod(-t_top, 1);
            case "UD"
                frac = mod(-t_bottom, 1);
            otherwise % UDU
                frac = 0;
        end
        disp(sprintf("Downstroke %.0f%% / upstroke %.0f%% of the wingbeat: %s with a %.3f wingbeat shift", ...
            100 * down_len, 100 * (1 - down_len), obj.stroke_order, frac))
    end

    % Black lines at the stroke reversals, light gray shading over the
    % downstroke, and "upstroke" / "downstroke" text near the top of the
    % plot. All hidden from the legend.
    % period: length of the wingbeat on the x-axis (1 in t/T, T in s;
    % t_top / t_bottom in the same units); x_max: the x-axis limit
    function draw_stroke_labels(~, ax, t_top, t_bottom, dual_plot, period, x_max)
        if nargin < 6
            period = 1;
        end
        if nargin < 7
            x_max = period;
        end
        if dual_plot
            yyaxis(ax, 'left')
        end
        xlim(ax, [0 x_max])
        yl = ylim(ax);
        ylim(ax, yl) % keep limits fixed while adding the shading

        % [start end] of each region on [0, 1], splitting at the wrap
        down = wrap_intervals(t_top, t_bottom);
        up = wrap_intervals(t_bottom, t_top);

        for k = 1:size(down, 1)
            p = patch(ax, down(k,[1 2 2 1]), yl([1 1 2 2]), [0.8 0.8 0.8]);
            p.FaceAlpha = 0.35;
            p.EdgeColor = 'none';
            p.HandleVisibility = 'off';
            p.PickableParts = 'none';
            try
                uistack(p, 'bottom'); % behind the curves
            catch
            end
        end

        for t = [t_top, t_bottom]
            xl = xline(ax, t, 'k', LineWidth=1.5);
            xl.HandleVisibility = 'off';
        end

        y_text = yl(2) - 0.03 * diff(yl);

        % match the legend's font, size and interpreter (latex); fall back
        % to the legend defaults if there's no legend on this axes
        lg = ax.Legend;
        if ~isempty(lg) && isvalid(lg)
            label_font = lg.FontName;
            label_size = lg.FontSize;
            label_interp = lg.Interpreter;
        else
            label_font = ax.FontName;
            label_size = 0.9 * ax.FontSize; % MATLAB's default legend size
            label_interp = "latex";
        end

        h_labels = [add_labels(down, "downstroke"), add_labels(up, "upstroke")];
        place_labels(h_labels);

        function h = add_labels(intervals, label)
            h = gobjects(1, 0);
            for m = 1:size(intervals, 1)
                width = diff(intervals(m,:));
                if width < 0.06 * period % too narrow to fit the text
                    continue
                end
                h(end+1) = text(ax, mean(intervals(m,:)), y_text, label, ...
                    HorizontalAlignment="center", VerticalAlignment="top", ...
                    FontName=label_font, FontSize=label_size, ...
                    Interpreter=label_interp, Color="k", Clipping="on"); %#ok<AGROW>
            end
        end

        % Labels go near the top of the plot unless curves (or the legend)
        % run through them there: then all of them move to the bottom, if
        % fewer curve points get in the way there. All labels stay on one
        % horizontal line.
        function place_labels(h)
            if isempty(h)
                return
            end
            curves = get_curves();
            hits_top = count_hits(h, curves);
            if hits_top == 0
                return
            end
            y_bottom = yl(1) + 0.03 * diff(yl);
            for m = 1:numel(h)
                h(m).Position(2) = y_bottom;
                h(m).VerticalAlignment = "bottom";
            end
            hits_bottom = count_hits(h, curves);
            if hits_bottom < hits_top
                disp("Stroke labels moved to the bottom of the plot (curves under them at the top)")
                return
            end
            for m = 1:numel(h) % no better at the bottom: back to the top
                h(m).Position(2) = y_text;
                h(m).VerticalAlignment = "top";
            end
        end

        % Every plotted line as [x, y] with y as a fraction of its own
        % y-axis (left or right), so curves on both sides of a dual plot
        % can be checked against the labels (drawn on the left axis)
        function curves = get_curves()
            curves = {};
            sides = "left";
            if dual_plot
                sides = ["left", "right"];
            end
            for side = sides
                if dual_plot
                    yyaxis(ax, side)
                end
                yl_side = ylim(ax);
                lns = findobj(ax.Children, 'flat', 'Type', 'line'); % not xline (ConstantLine)
                for ln = lns'
                    x = double(ln.XData(:));
                    y = double(ln.YData(:));
                    ok = isfinite(x) & isfinite(y);
                    if nnz(ok) < 2
                        continue
                    end
                    [x, ix] = unique(x(ok));
                    y = y(ok);
                    if numel(x) < 2
                        continue
                    end
                    curves{end+1} = [x, (y(ix) - yl_side(1)) / diff(yl_side)]; %#ok<AGROW>
                end
            end
            if dual_plot
                yyaxis(ax, 'left')
            end
        end

        % Curve points inside the labels' boxes (each curve sampled along
        % the label's width, so sparse curves count too), plus a large
        % penalty if a label overlaps the legend
        function hits = count_hits(h, curves)
            hits = 0;
            pad = 0.01; % fraction of the y range around the text
            for m = 1:numel(h)
                ext = h(m).Extent; % [x y w h], data units of the left axis
                y0 = (ext(2) - yl(1)) / diff(yl) - pad;
                y1 = (ext(2) + ext(4) - yl(1)) / diff(yl) + pad;
                xs = linspace(ext(1), ext(1) + ext(3), 40);
                for c = 1:numel(curves)
                    yi = interp1(curves{c}(:,1), curves{c}(:,2), xs);
                    hits = hits + nnz(yi >= y0 & yi <= y1);
                end
                if overlaps_legend(ext)
                    hits = hits + 1000;
                end
            end
        end

        function tf = overlaps_legend(ext)
            tf = false;
            lg_ax = ax.Legend;
            if isempty(lg_ax) || ~isvalid(lg_ax) || lg_ax.Visible == "off" || ...
                    ~strcmp(lg_ax.Units, ax.Units)
                return
            end
            ap = ax.InnerPosition;
            xl_ax = xlim(ax);
            r = [ap(1) + (ext(1) - xl_ax(1)) / diff(xl_ax) * ap(3), ...
                 ap(2) + (ext(2) - yl(1)) / diff(yl) * ap(4), ...
                 ext(3) / diff(xl_ax) * ap(3), ext(4) / diff(yl) * ap(4)];
            tf = rectint(r, lg_ax.Position) > 0;
        end

        function intervals = wrap_intervals(t_start, t_end)
            if t_start <= t_end
                intervals = [t_start, t_end];
            else
                intervals = [t_start, period; 0, t_end];
            end
        end
    end

    % ---------------------------------------------------------------
    % Lift fitted through y*w_x and x*w_y together (w_x & w_y)
    % ---------------------------------------------------------------
    % y*w_x (lift.vortX) gives the lift itself and the omega_y term its
    % time derivative (lift.vortY_rate = 2 rho U^2 int int omega_y dA, the
    % rate lift.vortY is the time integral of). Both are fitted together
    % with one Fourier series in the wingbeat phase (lift_vort_fit, "both"),
    % obj.lift_fit_H harmonics.

    % Phase-averaged w_x & w_y lift at the bins (same order and phase as
    % lift.vortX). c, H: the fit, in the bin-time phase t/T of bin_times
    % (bin k at (k-1+placement)/num_bins), which is the plotted t/T minus
    % 1/num_bins. Bins are weighted by their frames: the per-frame SDs of
    % the two estimates (get_frame_lift_sig) / sqrt(frames in the bin).
    function [var, c, H] = get_vortXY_lift(obj, case_files, cur_sel)
        var = [];  c = [];  H = 0;
        if obj.calc_bool
            lift = get_PIV_force(case_files, cur_sel, "lift", 1, false, default_trim_bounds());
        else
            if ~obj.file_has_var(case_files, "lift")
                disp("lift not saved for " + cur_sel + " - w_x & w_y not plotted")
                return
            end
            d = stb_load(case_files, "lift");
            lift = d.lift;
        end
        val = double(lift.vortX(:));
        nb = numel(val);
        placement = zeros(nb, 1);
        if obj.file_has_var(case_files, "bin_placement")
            pp = stb_load(case_files, "bin_placement");
            if numel(pp.bin_placement) == nb
                placement = double(pp.bin_placement(:));
                placement(~isfinite(placement)) = 0;
            end
        end
        phi = ((0:nb-1)' + placement / 100) / nb;   % bin_times / period
        freq = obj.get_case_wingbeat_freq(case_files, cur_sel);

        if isfield(lift, 'vortY_rate') && numel(lift.vortY_rate) == nb
            rate = double(lift.vortY_rate(:));
        elseif isfield(lift, 'vortY') && numel(lift.vortY) == nb
            % older integral files: the rate from lift.vortY, its periodic
            % time integral (mean rate lost, which the fit drops anyway)
            rate = periodic_ddt(double(lift.vortY(:)), phi / freq, 1 / freq);
            disp("No lift.vortY_rate for " + cur_sel + ": w_y rate from d/dt of lift.vortY (reprocess for the saved rate)")
        else
            disp("No omega_y lift for " + cur_sel + " - w_x & w_y not plotted")
            return
        end

        % weights: per-frame SDs / sqrt(frames per bin)
        sig = struct();
        [sx, sy, sig_src] = obj.get_frame_lift_sig(case_files, cur_sel);
        if ~isempty(sx)
            n = ones(nb, 1);
            if obj.file_has_var(case_files, "bin_count")
                bc = stb_load(case_files, "bin_count");
                if numel(bc.bin_count) == nb, n = max(double(bc.bin_count(:)), 1); end
            end
            sig.x = sx ./ sqrt(n);
            sig.y = sy ./ sqrt(n);
        else
            sig_src = "value and derivative per radian weighted equally (no per-frame SDs)";
        end

        [c, H, info] = lift_vort_fit(phi, val, rate, freq, obj.lift_fit_H, "both", sig);
        var = reshape(harmonic_basis(phi, H) * c, size(lift.vortX));
        fprintf("w_x & w_y (%s): H = %d, weights from %s; RMS residual %.3g N (value), %.3g N/s (rate)\n", ...
            cur_sel, H, sig_src, info.rms_val, info.rms_rate);
    end

    % Measurement noise of the two lift estimates per frame: from the
    % per-frame lift (lift_frames), the residuals of each wingbeat's frames
    % about its own fit (inst_lift_wingbeats, W.noise), so real
    % wingbeat-to-wingbeat variation is not counted. Without lift_frames,
    % the median frame-to-frame SD within the bins (lift_before_std), which
    % does include that variation. [] if neither is saved.
    function [sx, sy, src] = get_frame_lift_sig(obj, case_files, cur_sel)
        sx = [];  sy = [];  src = "";
        W = obj.get_inst_wingbeats(case_files, cur_sel);
        if ~isempty(W) && isfinite(W.noise.x) && isfinite(W.noise.y) && W.noise.x > 0 && W.noise.y > 0
            sx = W.noise.x;  sy = W.noise.y;
            src = sprintf("per-frame noise (%.3g N, %.3g N/s)", sx, sy);
            return
        end
        if obj.file_has_var(case_files, "lift_before_std")
            d = stb_load(case_files, "lift_before_std");
            if isfield(d.lift_before_std, 'vortX') && isfield(d.lift_before_std, 'vortY_rate')
                sx = median(d.lift_before_std.vortX, "omitnan");
                sy = median(d.lift_before_std.vortY_rate, "omitnan");
                src = sprintf("frame SD within bins, incl. real wingbeat variation (%.3g N, %.3g N/s; run main_inst_lift for the noise)", sx, sy);
            end
        end
    end

    % Wingbeat frequency the frame phases advance at (freq_avg, which
    % frame_to_bin phases with), else the mean phase-averaged speed, else
    % the case name's
    function freq = get_case_wingbeat_freq(obj, case_files, cur_sel)
        freq = NaN;
        if obj.file_has_var(case_files, "freq_avg")
            d = stb_load(case_files, "freq_avg");
            freq = mean(double(d.freq_avg), "omitnan");
        end
        if ~(isfinite(freq) && freq > 0) && obj.file_has_var(case_files, "phase_avg_speed")
            d = stb_load(case_files, "phase_avg_speed");
            freq = mean(double(d.phase_avg_speed), "omitnan");
        end
        if ~(isfinite(freq) && freq > 0)
            [~, ~, freq] = parse_name(cur_sel);
        end
    end

    % Fits of every fully resolved wingbeat (inst_lift_wingbeats) at the
    % plotted phases time = (1:n)/n. The frame phases are put in the
    % plotted phase of the phase-averaged curves: a bin with mean frame
    % phase phi is plotted at phi - bin_offset + 0.5/num_bins. W = [] if
    % the case has no per-frame lift (lift_frames, main_inst_lift).
    % rate_name: per-frame rate the derivative fits use, "vortY_rate"
    % (default) or "vortY_tilt_rate" (x*w_y (tilt))
    function [W, time, nb] = get_inst_wingbeats(obj, case_files, cur_sel, rate_name)
        if nargin < 4, rate_name = "vortY_rate"; end
        W = [];  time = [];  nb = [];
        if ~obj.file_has_var(case_files, "lift_frames")
            return
        end
        d = stb_load(case_files, "lift_frames", "norm_frame_pos", "num_bins");
        lf = d.lift_frames;
        if numel(d.norm_frame_pos) ~= numel(lf.vortX)
            disp("lift_frames of " + cur_sel + " has " + numel(lf.vortX) + " frames, norm_frame_pos " + ...
                numel(d.norm_frame_pos) + " - rerun main_inst_lift for this case")
            return
        end
        nb = double(d.num_bins);
        off = 0;
        if obj.file_has_var(case_files, "bin_offset")
            b = stb_load(case_files, "bin_offset");
            off = double(b.bin_offset);
        end
        image = [];
        if obj.file_has_var(case_files, "frame_table")
            ft = stb_load(case_files, "frame_table");
            if isfield(ft.frame_table, 'image') && numel(ft.frame_table.image) >= numel(lf.vortX)
                image = ft.frame_table.image(1:numel(lf.vortX));
            end
        end
        freq = obj.get_case_wingbeat_freq(case_files, cur_sel);
        n = obj.INST_EVAL_POINTS;
        time = (1:n) / n;
        tau = mod(double(d.norm_frame_pos(:)') - off + 0.5 / nb, 1);
        if ~isfield(lf, rate_name)
            disp("No lift_frames." + rate_name + " for " + cur_sel + ...
                " - rerun main_inst_lift for this case")
            W = [];
            return
        end
        W = inst_lift_wingbeats(lf.vortX, lf.(rate_name), tau, freq, obj.lift_fit_H, time, image);
        W.freq = freq;
    end

    % Time-resolved lift of every fully resolved wingbeat, one column per
    % wingbeat, and the phase-averaged w_x & w_y curve at the same phases
    % (ref, [] if unavailable). Prints, once per case and plot, the noise
    % of the two estimates and how much of the spread across wingbeats is
    % noise (see inst_lift_wingbeats).
    function [V, time, ref] = get_inst_lift(obj, case_files, cur_sel, var_name)
        V = [];  ref = [];
        [W, time, nb] = obj.get_inst_wingbeats(case_files, cur_sel);
        if isempty(W)
            disp("No per-frame lift (lift_frames) for " + cur_sel + ...
                " - run main_inst_lift (STB Processing) for this case")
            return
        end
        switch var_name
            case "inst_lift.vortX",  V = W.vortX;
            case "inst_lift.vortY",  V = W.vortY;
            case "inst_lift.vortY_tilt"
                % same per-wingbeat rate-only fit, tilting rate
                Wt = obj.get_inst_wingbeats(case_files, cur_sel, "vortY_tilt_rate");
                if isempty(Wt), return; end
                V = Wt.vortY;
            otherwise,               V = W.vortXY;
        end
        if isempty(V)
            disp("No fully resolved wingbeats in " + cur_sel + " (" + W.num_skipped + " incomplete)")
            return
        end

        [~, c, H] = obj.get_vortXY_lift(case_files, cur_sel);
        if ~isempty(c) && all(isfinite(c))
            ref = harmonic_basis(time - 1 / nb, H) * c;
        end

        if ismember(string(cur_sel), obj.inst_diag_printed)
            return
        end
        obj.inst_diag_printed(end+1) = string(cur_sel);
        fprintf("\n%s: %d wingbeats (%d skipped: at the ends, gaps or NaN lift), %.1f frames each, H = %d / %d / %d (y*w_x / x*w_y / both, median)\n", ...
            cur_sel, size(V, 2), W.num_skipped, mean(W.num_frames), round(median(W.H, 2)));
        fprintf("  measurement noise per frame (residuals about each wingbeat's own fit):\n");
        fprintf("    y*w_x %.4f N;  w_y rate %.4g N/s = %.4f N per radian of phase (%.2f x the y*w_x noise)\n", ...
            W.noise.x, W.noise.y, W.noise.y / (2*pi*W.freq), W.noise.y / (2*pi*W.freq) / W.noise.x);
        fprintf("  RMS over the wingbeat, N:        y*w_x    x*w_y    w_x & w_y\n");
        fprintf("    noise error of one curve       %.4f   %.4f   %.4f   (from the fit, noise only)\n", W.pred_err);
        fprintf("    spread across wingbeats        %.4f   %.4f   %.4f   (real variation + noise)\n", W.spread);
        fprintf("    -> real wingbeat variation     %.4f   %.4f   %.4f\n", W.real_var);
        if ~isempty(ref)
            est = ["vortX", "vortY", "vortXY"];
            rms_k = zeros(1, 3);
            for q = 1:3
                dV = W.(est(q)) - ref;
                if est(q) == "vortY", dV = (W.vortY - mean(W.vortY, 1)) - (ref - mean(ref)); end
                rms_k(q) = median(sqrt(mean(dV.^2, 1)));
            end
            fprintf("    median RMS from phase avg      %.4f   %.4f   %.4f   (phase avg w_x & w_y, peak-to-peak %.3f N)\n", ...
                rms_k, max(ref) - min(ref));
        end
    end

    % Steady-case lift.vortX subtracted from y*w_x and w_x & w_y with PIV
    % Body Sub (as for the phase-averaged curves); [] if not found
    function body = get_body_lift_vortX(obj, type, amp, cur_sel)
        body = [];
        try
            [file_path_t, secondary_file_path_t] = obj.get_PIV_sub_file_paths(type, amp);
            if obj.calc_bool
                body = get_PIV_force(file_path_t, "", "lift.vortX", 0, false, default_trim_bounds());
            elseif obj.file_has_var(secondary_file_path_t, "lift")
                d = stb_load(secondary_file_path_t, "lift");
                body = d.lift.vortX;
            end
        catch err
            disp(err.message)
        end
        if isempty(body)
            disp("No " + obj.PIV_sub_case + " lift.vortX to subtract from the time-resolved lift of " + cur_sel)
        end
    end

    % One thin, faint line per wingbeat (one legend entry for them all)
    % and the phase-averaged reference over them
    function plot_inst_data(obj, ax, ax_target, time, V, ref, ref_label, index, dual_plot, plot_idx, ...
            cur_sel, color_params, ylabs)
        time = time * obj.get_time_scale(cur_sel); % s with Normalize X-axis off
        color = obj.get_curve_color(cur_sel, color_params, index);
        % opaque, lightened towards white (savefig drops the alpha of an
        % RGBA line colour, which reset the saved lines to the default
        % colours)
        line_color = 1 - 0.6 * (1 - color);
        legend_entry = obj.get_aligned_legend_entry(cur_sel, index) + ...
            " (" + size(V, 2) + " wingbeats)";
        if length(obj.inds) == 1 && length(obj.selection) == 1
            legend_entry = obj.get_type_legend_label(index) + " (" + size(V, 2) + " wingbeats)";
        end
        for a = [ax, ax_target]
            if dual_plot
                if plot_idx == 1, yyaxis(a, 'left'); else, yyaxis(a, 'right'); end
            end
            inst_style = '-';
            if isfield(color_params, 'case_line_styles') && color_params.case_line_styles
                inst_style = char(obj.get_case_line_style(cur_sel)); % cases and variables both vary
            end
            h = plot(a, time, V, 'Color', line_color, 'LineWidth', 0.5, ...
                'LineStyle', inst_style, 'Marker', 'none', 'HandleVisibility', 'off');
            h(1).HandleVisibility = 'on';
            h(1).DisplayName = legend_entry;
            if ~isempty(ref)
                plot(a, time, ref, 'Color', [0 0 0], 'LineWidth', 2.5, 'LineStyle', '--', ...
                    'DisplayName', ref_label + " - " + obj.escape_latex_text(obj.get_case_label(cur_sel)));
            end
            grid(a, 'on');
            legend(a, Location="best", Interpreter="latex");
            xlabel(a, obj.get_time_axis_label(), Interpreter="latex")
            xlim(a, [0 obj.get_time_axis_max()])
            if dual_plot
                yyaxis(a, 'left');  ylabel(a, ylabs(1), Interpreter="latex");  a.YAxis(1).Color = 'k';
                yyaxis(a, 'right'); ylabel(a, ylabs(2), Interpreter="latex");  a.YAxis(2).Color = 'k';
            else
                ylabel(a, obj.get_single_axis_label(), Interpreter="latex")
            end
            a.FontSize = 18;
        end
        unit = " N";
        if obj.y_norm, unit = ""; end
        disp(legend_entry + ": mean " + mean(V, "all", "omitnan") + unit + ", wingbeat-to-wingbeat SD " + ...
            mean(std(V, 0, 2, "omitnan"), "omitnan") + unit)
    end

    function plot_data(obj, ax, ax_target, time, var, index, dual_plot, plot_idx, cur_sel, color_params, ylabs, plot_options)
        if nargin < 12 || isempty(plot_options)
            plot_options = struct();
        end

        has_legend_override = isfield(plot_options, 'legend_entry') && strlength(string(plot_options.legend_entry)) > 0;
        has_line_style = isfield(plot_options, 'line_style') && strlength(string(plot_options.line_style)) > 0;
        has_marker = isfield(plot_options, 'marker') && strlength(string(plot_options.marker)) > 0;
        has_y_axis = isfield(plot_options, 'y_axis') && strlength(string(plot_options.y_axis)) > 0;
        has_std = isfield(plot_options, 'std') && numel(plot_options.std) == numel(var);
        time = time * obj.get_time_scale(cur_sel); % s with Normalize X-axis off

        [amp, type, freq] = parse_name(cur_sel);
        % Get color for this case name
        original_color = obj.get_curve_color(cur_sel, color_params, index);
        % markers tell variables apart only when several cases are plotted,
        % and only with Markers On
        use_markers = obj.markers_on && ~(isfield(color_params, 'single_case') && color_params.single_case);

        if dual_plot
            if has_y_axis
                axis_side = string(plot_options.y_axis);
            elseif plot_idx == 1
                axis_side = "left";
            else
                axis_side = "right";
            end

            if axis_side == "left"
                yyaxis(ax, 'left')
                line = plot(ax, time, var);
                % for hidden figure for saving
                yyaxis(ax_target, 'left')
                line_h = plot(ax_target, time, var);
            else
                yyaxis(ax, 'right')
                line = plot(ax, time, var);
                % for hidden figure for saving
                yyaxis(ax_target, 'right')
                line_h = plot(ax_target, time, var);
            end
            % Code below is for when force axes have different
            % units/legends
            % if strcmp(ylabel_one, obj.y_labels(index))
            %     yyaxis(ax, 'left')
            %     line = plot(ax, time, var);
            % elseif strcmp(ylabel_two, obj.y_labels(index))
            %     yyaxis(ax, 'right')
            %     line = plot(ax, time, var);
            % end
        else
            line = plot(ax, time, var);
            % for hidden figure for saving
            line_h = plot(ax_target, time, var);
        end
            
            if has_legend_override
                legend_entry = string(plot_options.legend_entry);
            else
                legend_entry = obj.get_aligned_legend_entry(cur_sel, index);
            end

            if has_line_style
                line.LineStyle = char(plot_options.line_style);
                line_h.LineStyle = char(plot_options.line_style);
            elseif isfield(color_params, 'case_line_styles') && color_params.case_line_styles
                % cases and variables both vary: line style = case
                line_style = obj.get_case_line_style(cur_sel);
                line.LineStyle = char(line_style);
                line_h.LineStyle = char(line_style);
            end

            if ~use_markers
                % no markers for a single case
            elseif has_marker
                line.Marker = char(plot_options.marker);
                line_h.Marker = char(plot_options.marker);
            else
                piv_force_marker = obj.get_piv_force_marker(index);
                if strlength(piv_force_marker) > 0
                    line.Marker = char(piv_force_marker);
                    line_h.Marker = char(piv_force_marker);
                end
            end

            disp(legend_entry + ", mean: " + mean(var))
            disp(legend_entry + ", range: " + range(var))
            line.DisplayName = legend_entry;
            line.Color = original_color;
            line.LineWidth = 2;

            line_h.DisplayName = legend_entry;
            line_h.Color = original_color;
            line_h.LineWidth = 2;

            % shaded +/- 1 SD band, on the same y-axis side as the line
            % (still the active yyaxis side after the plot calls above)
            if has_std
                obj.draw_std_band(ax, time, var, plot_options.std, original_color);
                obj.draw_std_band(ax_target, time, var, plot_options.std, original_color);
                disp(legend_entry + ", mean SD: " + mean(plot_options.std, "omitnan"))
            end
            % if contains(type, "UP")
            %     line.LineStyle = "--";
            % end

            grid(ax, 'on');
            legend(ax, Location="best", Interpreter="latex");
            % for hidden figure for saving
            grid(ax_target, 'on');
            legend(ax_target, Location="best", Interpreter="latex");
            xlabel(ax, obj.get_time_axis_label(), Interpreter="latex")
            xlabel(ax_target, obj.get_time_axis_label(), Interpreter="latex")
            % always one wingbeat (auto limits would round up to 1.2); the
            % longest period plotted in seconds
            xlim(ax, [0 obj.get_time_axis_max()])
            xlim(ax_target, [0 obj.get_time_axis_max()])

            % if ~isempty(obj.inds)
            %     if length(obj.inds) > 1
            %         for n = 2:length(obj.inds)
            %             if ~strcmp(obj.y_labels(obj.inds(n-1)), obj.y_labels(obj.inds(n)))
            %                 dual_plot = true;
            %                 ylabel_one = obj.y_labels(obj.inds(n-1));
            %                 ylabel_two = obj.y_labels(obj.inds(n));
            %             end
            %         end
            %     end
            % end

            if dual_plot
                yyaxis(ax, 'left')
                ylabel(ax, ylabs(1), Interpreter="latex")
                ax.YAxis(1).Color = 'k';
                yyaxis(ax, 'right')
                ylabel(ax, ylabs(2), Interpreter="latex")
                ax.YAxis(2).Color = 'k';

                % for hidden figure for saving
                yyaxis(ax_target, 'left')
                ylabel(ax_target, ylabs(1), Interpreter="latex")
                ax_target.YAxis(1).Color = 'k';
                yyaxis(ax_target, 'right')
                ylabel(ax_target, ylabs(2), Interpreter="latex")
                ax_target.YAxis(2).Color = 'k';
            elseif ~isempty(obj.inds)
                ylabel(ax, obj.get_single_axis_label(), Interpreter="latex")
                % for hidden figure for saving
                ylabel(ax_target, obj.get_single_axis_label(), Interpreter="latex")
            end
            
        ax.FontSize = 18;
        ax_target.FontSize = 18;
    end
end
end