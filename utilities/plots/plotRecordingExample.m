function h = plotRecordingExample(interval, varargin)
% plotRecordingExample  Figure-ready plot of LFP/wideband traces and spikes
%
%   h = plotRecordingExample(interval, 'basepath', '/path/to/session', ...)
%
% INPUTS
%   interval            [start stop], in seconds from the start of the recording
%
% <optional>
%   basepath            session folder (default pwd)
%   session, spikes, cell_metrics
%                       structs; loaded from basepath when not given (cell_metrics only if
%                       needed for the spike colors)
%   continuous          samples x nChannels matrix already loaded for the interval (default:
%                       read from the .lfp or .dat file)
%   use_lfp_file        true (default, .lfp at srLfp) or false (.dat at sr)
%   sr                  sampling rate of 'continuous' (default from session)
%   include_shanks      'all' (default) or vector of electrode groups
%   includeUnits        units to show (indices in spikes, = cell number within the session),
%                       logical or indices. Default all.
%   cellTypes           cellstr, cell type per unit (e.g. from a project-level reclassification).
%                       One entry per includeUnits if given, otherwise per unit in spikes.
%                       Overrides cell_metrics for spikeColorMap 'type'.
%   units_mode          'raster' (default, rows below the traces, sorted by cell type and
%                       number of spikes), 'raster_shank' (sorted by shank and number of spikes),
%                       'inline' (spikes on the trace of their max channel) or 'none'
%   spikeColorMap       'type' (default), 'subtype', 'black' or 'shank'
%   typeOrder           order of cell types in the raster (top to bottom)
%                       (default {'CAMK2+','PV+','SST+','ID2+','VIP+'}, others after)
%   spikesSize          marker size (default 5)
%   colormap_electrodes colormap for the traces (default 'gray'; 'black' for all black)
%   smoothOpt           smoothing window in samples (default 3; 1 = none)
%   y_separation        separation between channels, uV (default 200)
%   shank_separation    extra separation between shanks, uV (default 400)
%   y_spikes_separation separation between raster rows, uV (default 50)
%   traceGain           multiplies the traces (default 1)
%   scaleBar            [uV s] scale bar at the bottom right, e.g. [500 0.1]; [] = none (default)
%   newFigure           true (default) or false (plot in the current axes, e.g. a subplot)
%
% OUTPUT
%   h                   struct with figure, axes, trace and raster handles, unit order
%
% MV 2025, revised 2026

% ---------------- Parse options ----------------
p = inputParser;
addRequired(p, 'interval', @(x) isnumeric(x) && numel(x) == 2 && x(2) > x(1));
addParameter(p, 'basepath', pwd, @ischar);
addParameter(p, 'session', [], @(x) isempty(x) || isstruct(x));
addParameter(p, 'spikes', [], @(x) isempty(x) || isstruct(x));
addParameter(p, 'cell_metrics', [], @(x) isempty(x) || isstruct(x));
addParameter(p, 'continuous', [], @isnumeric);
addParameter(p, 'use_lfp_file', true, @islogical);
addParameter(p, 'sr', [], @isnumeric);
addParameter(p, 'include_shanks', 'all');
addParameter(p, 'includeUnits', []);
addParameter(p, 'cellTypes', {}, @iscell);
addParameter(p, 'units_mode', 'raster', @ischar);
addParameter(p, 'spikeColorMap', 'type', @ischar);
addParameter(p, 'typeOrder', {'CAMK2+','PV+','SST+','ID2+','VIP+'}, @iscell);
addParameter(p, 'spikesSize', 5, @isscalar);
addParameter(p, 'colormap_electrodes', 'gray', @ischar);
addParameter(p, 'smoothOpt', 3, @isscalar);
addParameter(p, 'y_separation', 200, @isscalar);
addParameter(p, 'shank_separation', 400, @isscalar);
addParameter(p, 'y_spikes_separation', 50, @isscalar);
addParameter(p, 'traceGain', 1, @isscalar);
addParameter(p, 'scaleBar', [], @isnumeric);
addParameter(p, 'newFigure', true, @islogical);
parse(p, interval, varargin{:});
o = p.Results;
interval = interval(:)';
unitsMode = lower(o.units_mode);
colorMode = lower(o.spikeColorMap);

% ----------------- Load files (from basepath, not pwd) -----------------
session = o.session;
if isempty(session)
    session = loadSession(o.basepath);
end
spikes = o.spikes;
if isempty(spikes) && ~strcmp(unitsMode, 'none')
    spikes = loadSpikes('basepath', o.basepath);
end

if isempty(o.continuous)
    if o.use_lfp_file
        sr = session.extracellular.srLfp; ext = 'lfp';
    else
        sr = session.extracellular.sr; ext = 'dat';
    end
    binFile = fullfile(o.basepath, [session.general.name '.' ext]);
    if ~exist(binFile, 'file')
        d = dir(fullfile(o.basepath, ['*.' ext]));
        if isempty(d), error('No .%s file in %s', ext, o.basepath); end
        binFile = fullfile(o.basepath, d(1).name);
    end
    continuous = LoadBinary(binFile, 'frequency', sr, 'start', interval(1), ...
        'duration', diff(interval), 'nChannels', session.extracellular.nChannels);
else
    continuous = o.continuous;
    sr = o.sr;
    if isempty(sr)
        if o.use_lfp_file, sr = session.extracellular.srLfp; else, sr = session.extracellular.sr; end
    end
end
lsb = 0.195;                                    % uV per bit (Intan default)
if isfield(session.extracellular, 'leastSignificantBit') && ~isempty(session.extracellular.leastSignificantBit)
    lsb = session.extracellular.leastSignificantBit;
end
x_time = (0:size(continuous,1)-1)' / sr;

% ----------------- Units to show and their colors -----------------
nUnits = 0;
if ~strcmp(unitsMode, 'none')
    nUnits = numel(spikes.times);
end
units = 1:nUnits;
if ~isempty(o.includeUnits)
    if islogical(o.includeUnits), units = find(o.includeUnits(:)'); else, units = o.includeUnits(:)'; end
end
unitType = repmat({''}, 1, nUnits);
if ~isempty(o.cellTypes)
    if numel(o.cellTypes) == numel(units)
        unitType(units) = o.cellTypes;
    elseif numel(o.cellTypes) == nUnits
        unitType = o.cellTypes(:)';
    else
        error('cellTypes must have one entry per includeUnits (or per unit in spikes)');
    end
end
needMetrics = nUnits > 0 && ((strcmp(colorMode, 'type') && isempty(o.cellTypes)) || strcmp(colorMode, 'subtype') ...
    || (strcmp(unitsMode, 'inline') && ~isfield(spikes, 'maxWaveformCh1')));
cell_metrics = o.cell_metrics;
if needMetrics && isempty(cell_metrics)
    cell_metrics = loadCellMetrics('basepath', o.basepath);
end
if nUnits > 0 && isempty(o.cellTypes)
    if strcmp(colorMode, 'subtype')
        unitType = cell_metrics.ground_truth_classification.cell_types;
    elseif strcmp(colorMode, 'type')
        unitType = cell_metrics.putativeCellType;
    end
end
if nUnits > 0
    if isfield(spikes, 'shankID'), shankID = spikes.shankID(:)'; else, shankID = ones(1, nUnits); end
    if isfield(spikes, 'maxWaveformCh1'), maxCh = spikes.maxWaveformCh1(:)';
    elseif ~isempty(cell_metrics), maxCh = cell_metrics.maxWaveformCh1(:)';
    else, maxCh = nan(1, nUnits); end
    unitColor = zeros(nUnits, 3);
    cmapShank = lines(max(shankID));
    for ii = units
        switch colorMode
            case 'black', unitColor(ii,:) = [0 0 0];
            case 'shank', unitColor(ii,:) = cmapShank(shankID(ii),:);
            otherwise,    unitColor(ii,:) = getColors(unitType{ii});
        end
    end
end

% ---------------- Traces ----------------
if ischar(o.include_shanks) && strcmpi(o.include_shanks, 'all')
    shanks = 1:numel(session.extracellular.electrodeGroups.channels);
else
    shanks = o.include_shanks(:)';
end
nTraces = numel([session.extracellular.electrodeGroups.channels{shanks}]);
if strcmpi(o.colormap_electrodes, 'black')
    cmapElec = zeros(nTraces, 3);
else
    cmapFunc = str2func(o.colormap_electrodes);
    cmapElec = cmapFunc(nTraces + 5);            % +5: avoid the lightest colors
end

if o.newFigure
    h.fig = figure;
else
    h.fig = gcf;
end
h.ax = gca; hold on
h.traces = gobjects(0);
y_offset = 0; count = 1;
for sh = shanks
    chans = session.extracellular.electrodeGroups.channels{sh};
    for jj = 1:numel(chans)
        v = smooth(double(continuous(:, chans(jj))) * lsb, o.smoothOpt) * o.traceGain + y_offset;
        h.traces(end+1) = plot(x_time, v, 'Color', cmapElec(count,:));
        count = count + 1;

        if strcmp(unitsMode, 'inline')
            for ii = units(maxCh(units) == chans(jj))
                st = spikes.times{ii}(InIntervals(spikes.times{ii}, interval)) - interval(1);
                plot(st, interp1(x_time, v, st), '.', 'MarkerSize', o.spikesSize, 'MarkerEdgeColor', unitColor(ii,:));
            end
        end
        y_offset = y_offset - o.y_separation;
    end
    y_offset = y_offset - o.shank_separation;
end

% ---------------- Raster below the traces ----------------
h.raster = gobjects(0); h.unitOrder = [];
if any(strcmp(unitsMode, {'raster', 'raster_shank'})) && ~isempty(units)
    nSpk = zeros(1, nUnits); st = cell(1, nUnits);
    for ii = units
        st{ii} = spikes.times{ii}(InIntervals(spikes.times{ii}, interval)) - interval(1);
        nSpk(ii) = numel(st{ii});
    end
    show = units(nSpk(units) > 0);
    if strcmp(unitsMode, 'raster_shank')
        key1 = shankID(show);
    else
        [isKnown, key1] = ismember(lower(unitType(show)), lower(o.typeOrder));
        key1(~isKnown) = numel(o.typeOrder) + 1;
    end
    [~, idx] = sortrows([key1(:) -nSpk(show)'], [1 2]);   % group, then most active on top
    order = show(idx);
    y = y_offset;
    for kk = 1:numel(order)
        ii = order(kk);
        if kk > 1 && key1(idx(kk)) ~= key1(idx(kk-1))
            y = y - o.y_spikes_separation;            % gap between groups
        end
        h.raster(end+1) = plot(st{ii}, y * ones(size(st{ii})), '.', 'MarkerSize', o.spikesSize, ...
            'MarkerEdgeColor', unitColor(ii,:));
        y = y - o.y_spikes_separation;
    end
    h.unitOrder = order;
end

% ---------------- Axes ----------------
xlim([0 diff(interval)]);
set(gca, 'TickDir', 'out', 'YTick', []);
ylabel('Channels'); xlabel('Time (s)');
if ~isempty(o.scaleBar)
    yl = ylim; x0 = diff(interval) * 1.01;
    plot([x0 x0], yl(1) + [0 o.scaleBar(1)], 'k', 'LineWidth', 1.5);
    text(x0, yl(1) + o.scaleBar(1)/2, sprintf(' %g \\muV', o.scaleBar(1)), 'VerticalAlignment', 'middle');
    if numel(o.scaleBar) > 1
        plot(x0 - [o.scaleBar(2) 0], yl(1) * [1 1], 'k', 'LineWidth', 1.5);
        text(x0 - o.scaleBar(2)/2, yl(1), sprintf('%g s', o.scaleBar(2)), ...
            'HorizontalAlignment', 'center', 'VerticalAlignment', 'top');
    end
    xlim([0 diff(interval) * 1.08]);
end

end
