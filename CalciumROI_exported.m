classdef CalciumROI_exported < matlab.apps.AppBase

    % Properties that correspond to app components
    properties (Access = public)
        CalciumAnalysisUIFigure        matlab.ui.Figure
        LoadProcessButton              matlab.ui.control.Button
        SmoothKernelEditField          matlab.ui.control.NumericEditField
        SmoothingkernelEditFieldLabel  matlab.ui.control.Label
        InitialFramestoExcludeEditField  matlab.ui.control.NumericEditField
        InitialFramestoExcludeEditFieldLabel  matlab.ui.control.Label
        TabGroup                       matlab.ui.container.TabGroup
        MainTab                        matlab.ui.container.Tab
        PlaybackFPSEditField           matlab.ui.control.NumericEditField
        PlaybackFPSEditFieldLabel      matlab.ui.control.Label
        FrameNumberLabel               matlab.ui.control.Label
        PlayButton                     matlab.ui.control.Button
        FrameSlider                    matlab.ui.control.Slider
        FrameSliderLabel               matlab.ui.control.Label
        UIAxes                         matlab.ui.control.UIAxes
        PhotoBleachCorrectionTab       matlab.ui.container.Tab
        BleachParamsTextArea           matlab.ui.control.TextArea
        BleachParamsTextAreaLabel      matlab.ui.control.Label
        UIAxes4                        matlab.ui.control.UIAxes
        UIAxes3                        matlab.ui.control.UIAxes
        ROISelectorTab                 matlab.ui.container.Tab
        ROISelectorPanel               matlab.ui.container.Panel
        ClearROIsButton                matlab.ui.control.Button
        ROIShapeDropDown               matlab.ui.control.DropDown
        ROIShapeDropDownLabel          matlab.ui.control.Label
        LoadROISetButton               matlab.ui.control.Button
        SaveROISetButton               matlab.ui.control.Button
        SaveROIsButton                 matlab.ui.control.Button
        AddROIButton                   matlab.ui.control.Button
        ROIListBox                     matlab.ui.control.ListBox
        ROIListBoxLabel                matlab.ui.control.Label
        UIAxes2                        matlab.ui.control.UIAxes
        deltaFF0Tab                    matlab.ui.container.Tab
        CreateStackedFigureButton      matlab.ui.control.Button
        CreateSummaryFigureButton      matlab.ui.control.Button
        SavetoExcelButton              matlab.ui.control.Button
        BaselineframestoaverageforF0EditField  matlab.ui.control.NumericEditField
        BaselineframestoaverageforF0EditFieldLabel  matlab.ui.control.Label
        UIAxes5                        matlab.ui.control.UIAxes
        MultiFileComparisonTab         matlab.ui.container.Tab
        ShowMaxProjectionsButton       matlab.ui.control.Button
        EnableRegistrationCheckBox     matlab.ui.control.CheckBox
        SaveComparisontoExcelButton    matlab.ui.control.Button
        ComparisonUITable              matlab.ui.control.Table
        ClearConditionsButton          matlab.ui.control.Button
        AddConditionFileButton         matlab.ui.control.Button
        ConditionLabelEditField        matlab.ui.control.EditField
        ConditionLabelEditFieldLabel   matlab.ui.control.Label
        UIAxes6                        matlab.ui.control.UIAxes
        FileEditField                  matlab.ui.control.EditField
        FileEditFieldLabel             matlab.ui.control.Label
        SelectFileButton               matlab.ui.control.Button
        DirectoryEditField             matlab.ui.control.EditField
        DirectoryEditFieldLabel        matlab.ui.control.Label
        SelectDirectoryButton          matlab.ui.control.Button
    end

    
    properties (Access = private)
    RawStack            % H x W x N, double
    SmoothStack         % after mean smoothing
    CorrectedStack      % after photobleach correction
    RefImage            % max projection for ROI drawing
    BleachFitParams     % [a b c]
    MeanTraceRaw
    MeanTraceFit
    FrameIdxUsed        % vector of original frame indices used
    NFrames
    ImgHandleMain       % handle to imagesc object on app.UIAxes (main movie)
    ROIMasks = {}       % cell array of logical masks
    ROIGeometry = {}        % NEW: struct per ROI: .Type ('polygon'|'circle'|'freehand'), .Data (coords)
    ROIPositions = {}      % NEW: polygon vertices per ROI, for reuse on new files
    ROIHandlesOverlay   % graphics handles for ROI outlines on UIAxes2
    ROITraces           % NFrames x nROI, bleach-corrected mean intensity
    dFF0                % NFrames x nROI
    PlayTimerObj        % timer object for movie playback
    IsPlaying = false
   
    % Multi-File Comparison state (NEW)
    ConditionLabels = {}       % cell array of condition name strings, in add-order
    ConditionMeanDFF0 = []     % nROI x nConditions, mean dFF0 per ROI per condition
    ConditionF0 = []           % nROI x 1, locked in from the FIRST file added (baseline)
    ConditionRawTraces = {}    % cell array, one NFrames x nROI matrix per condition (raw/bleach-corrected)
    ConditionMaxProj = {}      % cell array of 2D max-projection images, one per condition
                                % (post-registration, if registration was applied)
    ConditionShiftXY = []      % nConditions x 2, [dx dy] applied relative to baseline
                                % (first row is always [0 0] since it IS the baseline)
    
    end
    
    methods (Access = private)
        
  function workingDir = local_getWorkingDir(app)
    % Returns the user-selected directory if valid, otherwise falls back to pwd.
    workingDir = app.DirectoryEditField.Value;
    if isempty(workingDir) || ~isfolder(workingDir)
        workingDir = pwd;
    end
end
        
function local_advanceFrame(app)
    % Timer callback: advance the main movie by one frame, looping.
    if isempty(app.CorrectedStack)
        return;
    end
    frameNum = round(app.FrameSlider.Value) + 1;
    if frameNum > app.NFrames
        frameNum = 1;
    end
    app.FrameSlider.Value = frameNum;
    app.ImgHandleMain.CData = app.CorrectedStack(:,:,frameNum);
    app.FrameNumberLabel.Text = sprintf('Frame: %d / %d', frameNum, app.NFrames);
    drawnow limitrate;
end

function local_playbackError(app)
    % Called if the playback timer throws — stops cleanly instead of hanging silently.
    if ~isempty(app.PlayTimerObj) && isvalid(app.PlayTimerObj)
        stop(app.PlayTimerObj);
        delete(app.PlayTimerObj);
    end
    app.PlayTimerObj = [];
    app.IsPlaying = false;
    app.PlayButton.Text = 'Play';
    uialert(app.CalciumAnalysisUIFigure, 'Playback stopped due to an internal error.', 'Playback error');
end

function fps = local_detectFrameRate(app, info)
    % Attempts to parse a frame rate / frame interval from common TIF metadata
    % conventions (ImageJ, ScanImage, Micro-Manager). Returns [] if nothing found.
    fps = [];
    try
        desc = '';
        if isfield(info(1), 'ImageDescription')
            desc = info(1).ImageDescription;
        end
        if isempty(desc)
            return;
        end

        % ImageJ style: "finterval=0.2" (seconds between frames)
        tok = regexp(desc, 'finterval\s*=\s*([\d.]+)', 'tokens', 'once');
        if ~isempty(tok)
            interval = str2double(tok{1});
            if interval > 0
                fps = 1 / interval;
                return;
            end
        end

        % ImageJ style: "fps=5.0"
        tok = regexp(desc, '(?<!f)fps\s*=\s*([\d.]+)', 'tokens', 'once');
        if ~isempty(tok)
            fps = str2double(tok{1});
            return;
        end

        % Generic: "frame_rate=5" or "framerate=5"
        tok = regexp(desc, 'frame[_]?rate\s*=\s*([\d.]+)', 'tokens', 'once');
        if ~isempty(tok)
            fps = str2double(tok{1});
            return;
        end

        % ScanImage style: "SI.hRoiManager.scanFrameRate = 5.0"
        tok = regexp(desc, 'scanFrameRate\s*=\s*([\d.]+)', 'tokens', 'once');
        if ~isempty(tok)
            fps = str2double(tok{1});
            return;
        end
    catch
        fps = []; % fail quietly — user can enter FPS manually
    end
end


function local_computeAndPlotDFF0(app)
    if isempty(app.ROITraces)
        return;
    end
    nBaseline = round(app.BaselineframestoaverageforF0EditField.Value);
    nBaseline = max(1, min(nBaseline, app.NFrames));

    nROIs = size(app.ROITraces, 2);
    t = (0:app.NFrames-1)';
    dFF0 = zeros(app.NFrames, nROIs);
    for r = 1:nROIs
        F0 = mean(app.ROITraces(1:nBaseline, r));
        dFF0(:, r) = (app.ROITraces(:, r) - F0) / F0;
    end
    app.dFF0 = dFF0;
    colors = lines(nROIs);   % same color scheme as ROI overlay / summary figure
    cla(app.UIAxes5);
    hold(app.UIAxes5, 'on');
    colors = lines(nROIs);
    for r = 1:nROIs
        plot(app.UIAxes5, t, dFF0(:, r), 'Color', colors(r,:), 'LineWidth', 1.2);
    end
    hold(app.UIAxes5, 'off');
    xlabel(app.UIAxes5, 'Frame'); ylabel(app.UIAxes5, '\DeltaF/F_0');
    legend(app.UIAxes5, arrayfun(@(r) sprintf('ROI %d', r), 1:nROIs, 'UniformOutput', false));
    title(app.UIAxes5, '\DeltaF/F_0 time series');
end

function params = local_fitExpDecay(app, t, y)
    c0 = min(y);
    a0 = max(y) - c0;
    if a0 <= 0
        a0 = 1;
    end
    b0 = 1 / max(t(end), 1);
    p0 = [a0, b0, c0];
    costFun = @(p) sum((p(1)*exp(-p(2)*t) + p(3) - y).^2);
    options = optimset('Display', 'off', 'MaxFunEvals', 5000, 'MaxIter', 5000);
    params = fminsearch(costFun, p0, options);
    if params(2) < 0
        params(2) = abs(params(2));
    end
   
end 
    
function local_styleROI(app, h, idx)
    % Applies compact, low-clutter styling to any ROI type, and deselects it
    % so it doesn't show the large edit handles/highlight right after drawing.
    h.Label = sprintf('%d', idx);   % short label instead of "ROI N"
    h.LabelAlpha = 0;               % transparent label background
    h.FaceAlpha = 0.12;             % subtle fill instead of solid highlight
    h.LineWidth = 1.5;
    try
        h.MarkerSize = 4;            % smaller vertex handles (polygon/freehand)
    catch
        % Circle ROIs don't expose MarkerSize in some releases — safe to ignore
    end
    h.Selected = false;             % removes the "actively editing" look
end

function h = local_drawROIFromGeometry(app, geom, idx)
    colors = lines(idx);
    thisColor = colors(idx, :);
    switch geom.Type
        case 'circle'
            h = drawcircle(app.UIAxes2, 'Center', geom.Center, 'Radius', geom.Radius, ...
                'Color', thisColor);
        case 'freehand'
            h = drawfreehand(app.UIAxes2, 'Position', geom.Position, 'Color', thisColor);
        otherwise
            h = drawpolygon(app.UIAxes2, 'Position', geom.Position, 'Color', thisColor);
    end
    app.local_styleROI(h, idx);
end


function local_refreshComparisonDisplay(app)
    nROIs = size(app.ConditionMeanDFF0, 1);
    nConditions = size(app.ConditionMeanDFF0, 2);
    roiNames = arrayfun(@(r) sprintf('ROI %d', r), (1:nROIs)', 'UniformOutput', false);

    app.ComparisonUITable.ColumnName = [{'ROI'}, app.ConditionLabels];
    app.ComparisonUITable.Data = [roiNames, num2cell(round(app.ConditionMeanDFF0, 4))];

    colors = lines(nROIs);
    cla(app.UIAxes6);
    hold(app.UIAxes6, 'on');
    xValues = 1:nConditions;
    for r = 1:nROIs
        plot(app.UIAxes6, xValues, app.ConditionMeanDFF0(r, :), '-o', ...
            'Color', colors(r,:), 'LineWidth', 1.5, 'MarkerFaceColor', colors(r,:));
    end
    hold(app.UIAxes6, 'off');
    app.UIAxes6.XTick = xValues;
    app.UIAxes6.XTickLabel = app.ConditionLabels;
    app.UIAxes6.XLim = [0.5, nConditions + 0.5];
    ylabel(app.UIAxes6, 'Mean \DeltaF/F_0');
    title(app.UIAxes6, 'Mean \DeltaF/F_0 across conditions');
    legend(app.UIAxes6, arrayfun(@(r) sprintf('ROI %d', r), 1:nROIs, 'UniformOutput', false), ...
        'Location', 'best');
end

function correctedStack = local_loadAndProcessFileForComparison(app, fullFilePath)
    % Runs the same load -> smooth -> bleach-correct pipeline as the Main tab,
    % but returns the result directly instead of writing to app properties,
    % so it never disturbs whatever is currently shown on the Main/PhotoBleach tabs.
    info = imfinfo(fullFilePath);
    nFramesTotal = numel(info);
    imgHeight = info(1).Height;
    imgWidth = info(1).Width;

    nExclude = round(app.InitialFramestoExcludeEditField.Value);
    nExclude = max(0, min(nExclude, nFramesTotal - 1));
    frameIdx = (nExclude + 1):nFramesTotal;
    nFrames = numel(frameIdx);

    stackRaw = zeros(imgHeight, imgWidth, nFrames, 'double');
    for k = 1:nFrames
        stackRaw(:,:,k) = double(imread(fullFilePath, frameIdx(k), 'Info', info));
    end

    kernelSize = round(app.SmoothKernelEditField.Value);
    if kernelSize >= 2
        if mod(kernelSize, 2) == 0
            kernelSize = kernelSize + 1;
        end
        h = fspecial('average', kernelSize);
        stackSmooth = zeros(size(stackRaw));
        for k = 1:nFrames
            stackSmooth(:,:,k) = imfilter(stackRaw(:,:,k), h, 'replicate');
        end
    else
        stackSmooth = stackRaw;
    end

    t = (0:nFrames-1)';
    meanTrace = squeeze(mean(mean(stackSmooth, 1), 2));
    fitParams = app.local_fitExpDecay(t, meanTrace);
    fittedCurve = fitParams(1)*exp(-fitParams(2)*t) + fitParams(3);
    normCurve = fittedCurve / fittedCurve(1);
    correctedStack = stackSmooth ./ reshape(normCurve, 1, 1, nFrames);
end

function [registeredStack, shiftXY] = local_registerToBaseline(app, movingStack, movingMaxProj, fixedMaxProj)
    % Estimates a simple XY translation (no rotation/scaling) that aligns
    % movingMaxProj to fixedMaxProj, via normalized cross-correlation, then
    % applies that same shift to every frame of movingStack.
    c = normxcorr2(movingMaxProj, fixedMaxProj);
    [~, idx] = max(c(:));
    [ypeak, xpeak] = ind2sub(size(c), idx);
    yoffSet = ypeak - size(movingMaxProj, 1);
    xoffSet = xpeak - size(movingMaxProj, 2);
    shiftXY = [xoffSet, yoffSet];

    nFramesLocal = size(movingStack, 3);
    registeredStack = zeros(size(movingStack));
    for k = 1:nFramesLocal
        registeredStack(:,:,k) = imtranslate(movingStack(:,:,k), [xoffSet, yoffSet], ...
            'FillValues', 0);
    end
    % Note: pixels shifted in from outside the original frame are filled with 0.
    % If your ROIs sit very close to the image edge, a large shift could clip
    % real signal there — check "Show Max Projections" if results look off for
    % an edge ROI specifically.
end

    end
    

    % Callbacks that handle component events
    methods (Access = private)

        % Code that executes after component creation
        function startupFcn(app)
           app.InitialFramestoExcludeEditField.Value = 0;
    app.SmoothKernelEditField.Value = 3;
    app.BaselineframestoaverageforF0EditField.Value = 10;
    app.PlaybackFPSEditField.Value = 5;
    app.ROIShapeDropDown.Items = {'Polygon','Circle','Freehand'};
    app.ROIShapeDropDown.Value = 'Polygon';
    app.FrameSlider.Limits = [1 2];
    app.PlayButton.Text = 'Play';
    app.ROIListBox.Items = {};
    app.ComparisonUITable.Data = {};
    app.ComparisonUITable.ColumnName = {};
    app.EnableRegistrationCheckBox.Value = true;
    title(app.UIAxes6, 'Mean \DeltaF/F_0 across conditions');

        end

        % Button pushed function: SelectDirectoryButton
        function SelectDirectoryButtonPushed(app, event)
            dirPath = uigetdir(pwd, 'Select directory containing TIF file');
    if isequal(dirPath, 0)
        return;
    end
    app.DirectoryEditField.Value = dirPath;
        end

        % Button pushed function: SelectFileButton
        function SelectFileButtonPushed(app, event)
            startDir = app.DirectoryEditField.Value;
    if isempty(startDir) || ~isfolder(startDir)
        startDir = pwd;
    end
    [fileName, filePath] = uigetfile({'*.tif;*.tiff','TIFF files'}, ...
        'Select TIF framestack', startDir);
    if isequal(fileName, 0)
        return;
    end
    app.FileEditField.Value = fullfile(filePath, fileName);
    % keep Directory field in sync
    app.DirectoryEditField.Value = filePath;
        end

        % Button pushed function: LoadProcessButton
        function LoadProcessButtonPushed(app, event)
      fullFilePath = app.FileEditField.Value;
    if isempty(fullFilePath) || ~isfile(fullFilePath)
        uialert(app.CalciumAnalysisUIFigure, 'Please select a valid TIF file first.', 'No file selected');
        return;
    end

    d = uiprogressdlg(app.CalciumAnalysisUIFigure, 'Title', 'Loading', 'Message', 'Reading TIF info...', ...
        'Indeterminate', 'on');

    info = imfinfo(fullFilePath);
    nFramesTotal = numel(info);
    imgHeight = info(1).Height;
    imgWidth  = info(1).Width;
 
    % --- Attempt to auto-detect frame rate from TIF metadata ---
    detectedFPS = app.local_detectFrameRate(info);
    if ~isempty(detectedFPS)
        app.PlaybackFPSEditField.Value = detectedFPS;
    end
    % If detection fails, whatever is currently in PlaybackFPSEditField
    % (default 5) is left untouched, so the user can set/override it manually.
    
    nExclude = round(app.InitialFramestoExcludeEditField.Value);
    nExclude = max(0, min(nExclude, nFramesTotal - 1));
    frameIdx = (nExclude + 1):nFramesTotal;
    nFrames = numel(frameIdx);
    app.FrameIdxUsed = frameIdx;
    app.NFrames = nFrames;

    d.Indeterminate = 'off';
    d.Message = 'Loading frames...';
    stackRaw = zeros(imgHeight, imgWidth, nFrames, 'double');
    for k = 1:nFrames
        stackRaw(:,:,k) = double(imread(fullFilePath, frameIdx(k), 'Info', info));
        d.Value = k / nFrames;
    end
    app.RawStack = stackRaw;

    d.Message = 'Applying smoothing...';
    kernelSize = round(app.SmoothKernelEditField.Value);
    if kernelSize >= 2
        if mod(kernelSize, 2) == 0
            kernelSize = kernelSize + 1;
        end
        h = fspecial('average', kernelSize);
        stackSmooth = zeros(size(stackRaw));
        for k = 1:nFrames
            stackSmooth(:,:,k) = imfilter(stackRaw(:,:,k), h, 'replicate');
        end
    else
        stackSmooth = stackRaw;
    end
    app.SmoothStack = stackSmooth;

    d.Message = 'Correcting photobleaching...';
    t = (0:nFrames-1)';
    meanTrace = squeeze(mean(mean(stackSmooth, 1), 2));
    fitParams = app.local_fitExpDecay(t, meanTrace);
    fittedCurve = fitParams(1)*exp(-fitParams(2)*t) + fitParams(3);
    normCurve = fittedCurve / fittedCurve(1);
    stackCorrected = stackSmooth ./ reshape(normCurve, 1, 1, nFrames);

    app.CorrectedStack = stackCorrected;
    app.BleachFitParams = fitParams;
    app.MeanTraceRaw = meanTrace;
    app.MeanTraceFit = fittedCurve;
    app.RefImage = max(stackCorrected, [], 3);

    % Reset ROI state (new file = start over, unless user reloads a saved ROI set)
    if ~isempty(app.ROIHandlesOverlay)
        delete(app.ROIHandlesOverlay(isgraphics(app.ROIHandlesOverlay)));
    end
    app.ROIMasks = {};
    app.ROIGeometry = {};
    app.ROIPositions = {};
    app.ROIHandlesOverlay = [];
    app.ROIListBox.Items = {};
    app.ROITraces = [];
    app.dFF0 = [];

    cla(app.UIAxes);
    app.ImgHandleMain = imagesc(app.UIAxes, stackCorrected(:,:,1));
    axis(app.UIAxes, 'image');
    colormap(app.UIAxes, 'gray');
    app.FrameSlider.Limits = [1, max(nFrames,2)];
    app.FrameSlider.Value = 1;
    app.FrameSlider.MajorTicks = round(linspace(1, nFrames, min(nFrames,10)));
    app.FrameNumberLabel.Text = sprintf('Frame: 1 / %d', nFrames);

    cla(app.UIAxes3);
    plot(app.UIAxes3, t, meanTrace, 'k.-', t, fittedCurve, 'r-', 'LineWidth', 1.2);
    legend(app.UIAxes3, {'Raw mean trace','Exponential fit'});
    xlabel(app.UIAxes3, 'Frame'); ylabel(app.UIAxes3, 'Mean intensity');
    title(app.UIAxes3, 'Bleach fit');

    correctedMeanTrace = squeeze(mean(mean(stackCorrected, 1), 2));
    cla(app.UIAxes4);
    plot(app.UIAxes4, t, correctedMeanTrace, 'b.-', 'LineWidth', 1.2);
    xlabel(app.UIAxes4, 'Frame'); ylabel(app.UIAxes4, 'Mean intensity');
    title(app.UIAxes4, 'After bleach correction');

    tau = 1 / fitParams(2);
    app.BleachParamsTextArea.Value = { ...
        sprintf('a = %.3f', fitParams(1)), ...
        sprintf('b (rate) = %.5f', fitParams(2)), ...
        sprintf('c (offset) = %.3f', fitParams(3)), ...
        sprintf('tau (1/b) = %.1f frames', tau)};

    cla(app.UIAxes2);
    imagesc(app.UIAxes2, app.RefImage);
    axis(app.UIAxes2, 'image');
    colormap(app.UIAxes2, 'gray');
    title(app.UIAxes2, 'Max projection — draw ROIs');

    close(d);

        end

        % Value changed function: FrameSlider
        function FrameSliderValueChanged(app, event)
            value = app.FrameSlider.Value;
            if isempty(app.CorrectedStack)
        return;
    end
    frameNum = round(app.FrameSlider.Value);
    app.FrameSlider.Value = frameNum; % snap to integer
    if isempty(app.ImgHandleMain) || ~isgraphics(app.ImgHandleMain)
        app.ImgHandleMain = imagesc(app.UIAxes, app.CorrectedStack(:,:,frameNum));
        axis(app.UIAxes, 'image'); colormap(app.UIAxes, 'gray');
    else
        app.ImgHandleMain.CData = app.CorrectedStack(:,:,frameNum);
    end
    app.FrameNumberLabel.Text = sprintf('Frame: %d / %d', frameNum, app.NFrames);
        
        end

        % Button pushed function: PlayButton
        function PlayButtonPushed(app, event)
           if isempty(app.CorrectedStack)
        return;
    end
    if app.IsPlaying
        if ~isempty(app.PlayTimerObj) && isvalid(app.PlayTimerObj)
            stop(app.PlayTimerObj);
            delete(app.PlayTimerObj);
        end
        app.PlayTimerObj = [];
        app.IsPlaying = false;
        app.PlayButton.Text = 'Play';
    else
        fps = app.PlaybackFPSEditField.Value;
        if isempty(fps) || fps <= 0
            fps = 5; % safe fallback
            app.PlaybackFPSEditField.Value = fps;
        end
        period = round((1/fps) * 1000) / 1000; % timer requires ms resolution, min 0.001
        period = max(period, 0.001);

        app.IsPlaying = true;
        app.PlayButton.Text = 'Pause';
        app.PlayTimerObj = timer( ...
            'ExecutionMode', 'fixedRate', ...
            'Period', period, ...
            'TimerFcn', @(~,~) app.local_advanceFrame(), ...
            'ErrorFcn', @(~,~) app.local_playbackError());
        start(app.PlayTimerObj);
    end
        end

        % Button pushed function: AddROIButton
        function AddROIButtonPushed(app, event)
           if isempty(app.RefImage)
        uialert(app.CalciumAnalysisUIFigure, 'Load and process a file first.', 'No data');
        return;
    end
    idx = numel(app.ROIMasks) + 1;
    colors = lines(idx);
    thisColor = colors(idx, :);
    shapeType = lower(app.ROIShapeDropDown.Value);  % 'polygon' | 'circle' | 'freehand'

    switch shapeType
        case 'circle'
            h = drawcircle(app.UIAxes2, 'Color', thisColor);
            if isempty(h.Center)
                delete(h); return;
            end
            geom = struct('Type', 'circle', 'Center', h.Center, 'Radius', h.Radius);
        case 'freehand'
            h = drawfreehand(app.UIAxes2, 'Color', thisColor);
            if isempty(h.Position)
                delete(h); return;
            end
            geom = struct('Type', 'freehand', 'Position', h.Position);
        otherwise % polygon
            h = drawpolygon(app.UIAxes2, 'Color', thisColor);
            if isempty(h.Position)
                delete(h); return;
            end
            geom = struct('Type', 'polygon', 'Position', h.Position);
    end

    app.local_styleROI(h, idx);

    mask = createMask(h, app.RefImage);
    app.ROIMasks{end+1} = mask;
    app.ROIGeometry{end+1} = geom;
    app.ROIHandlesOverlay = [app.ROIHandlesOverlay, h];

    items = app.ROIListBox.Items;
    items{end+1} = sprintf('ROI %d', idx);
    app.ROIListBox.Items = items;
        end

        % Button pushed function: ClearROIsButton
        function ClearROIsButtonPushed(app, event)
            if ~isempty(app.ROIHandlesOverlay)
        valid = isgraphics(app.ROIHandlesOverlay);
        delete(app.ROIHandlesOverlay(valid));
    end
    app.ROIHandlesOverlay = [];
    app.ROIMasks = {};
    app.ROIGeometry = {};
    app.ROIListBox.Items = {};
        end

        % Button pushed function: SaveROIsButton
        function SaveROIsButtonPushed(app, event)
            % Finalizes current ROI set: extracts bleach-corrected traces for THIS file.
    nROIs = numel(app.ROIMasks);
    if nROIs == 0
        uialert(app.CalciumAnalysisUIFigure, 'Draw or load at least one ROI first.', 'No ROIs');
        return;
    end

    nFrames = app.NFrames;
    roiTraces = zeros(nFrames, nROIs);
    for r = 1:nROIs
        mask = app.ROIMasks{r};
        for k = 1:nFrames
            frame = app.CorrectedStack(:,:,k);
            roiTraces(k, r) = mean(frame(mask));
        end
    end
    app.ROITraces = roiTraces;

    uialert(app.CalciumAnalysisUIFigure, sprintf('%d ROI(s) saved. Go to deltaF/F0 tab.', nROIs), ...
        'ROIs saved', 'Icon', 'success');

    app.local_computeAndPlotDFF0();
        end

        % Value changed function: BaselineframestoaverageforF0EditField
        function BaselineframestoaverageforF0EditFieldValueChanged(app, event)
            value = app.BaselineframestoaverageforF0EditField.Value;
            local_computeAndPlotDFF0(app);
        end

        % Button pushed function: SavetoExcelButton
        function SavetoExcelButtonPushed(app, event)
            if isempty(app.dFF0)
        uialert(app.CalciumAnalysisUIFigure, 'No deltaF/F0 data to export yet.', 'Nothing to save');
        return;
    end
    [fileName, filePath] = uiputfile('*.xlsx', 'Save Excel workbook as', ...
        fullfile(app.local_getWorkingDir(), 'dFF0_results.xlsx'));
    if isequal(fileName, 0)
        return;
    end
    xlsFullPath = fullfile(filePath, fileName);
    nROIs = size(app.dFF0, 2);
    roiNames = arrayfun(@(r) sprintf('ROI_%d', r), 1:nROIs, 'UniformOutput', false);
    t = (0:app.NFrames-1)';

    rawTable = array2table([t, app.ROITraces], 'VariableNames', [{'Frame'}, roiNames]);
    writetable(rawTable, xlsFullPath, 'Sheet', 'RawTraces');

    dFF0Table = array2table([t, app.dFF0], 'VariableNames', [{'Frame'}, roiNames]);
    writetable(dFF0Table, xlsFullPath, 'Sheet', 'dFF0');

    paramNames = {'FileName'; 'KernelSize'; 'BleachFit_a'; 'BleachFit_b'; ...
        'BleachFit_c'; 'NumBaselineFrames'}; %#ok<NASGU>
    paramValues = {app.FileEditField.Value; app.SmoothKernelEditField.Value; ...
        app.BleachFitParams(1); app.BleachFitParams(2); app.BleachFitParams(3); ...
        app.BaselineframestoaverageforF0EditField.Value};
    paramTable = table(paramNames, paramValues, 'VariableNames', {'Parameter','Value'});
    writetable(paramTable, xlsFullPath, 'Sheet', 'Parameters');

    uialert(app.CalciumAnalysisUIFigure, sprintf('Saved to %s', xlsFullPath), 'Export complete', 'Icon', 'success');
        end

        % Button pushed function: SaveROISetButton
        function SaveROISetButtonPushed(app, event)
            if isempty(app.ROIGeometry)
        uialert(app.CalciumAnalysisUIFigure, 'No ROIs to save yet.', 'Nothing to save');
        return;
    end
    [fileName, filePath] = uiputfile('*.mat', 'Save ROI set as', ...
        fullfile(app.local_getWorkingDir(), 'ROI_set.mat'));
    if isequal(fileName, 0)
        return;
    end
    roiGeometry = app.ROIGeometry; %#ok<NASGU>
    imageSize = size(app.RefImage);  %#ok<NASGU>
    save(fullfile(filePath, fileName), 'roiGeometry', 'imageSize');
    uialert(app.CalciumAnalysisUIFigure, sprintf('ROI set saved to %s', fileName), 'Saved', 'Icon', 'success');
        end

        % Button pushed function: LoadROISetButton
        function LoadROISetButtonPushed(app, event)
           if isempty(app.RefImage)
        uialert(app.CalciumAnalysisUIFigure, 'Load and process a file first.', 'No data');
        return;
    end
    [fileName, filePath] = uigetfile('*.mat', 'Select saved ROI set', app.local_getWorkingDir());
    if isequal(fileName, 0)
        return;
    end
    loaded = load(fullfile(filePath, fileName), 'roiGeometry', 'imageSize');

    if ~isequal(loaded.imageSize, size(app.RefImage))
        sel = uiconfirm(app.CalciumAnalysisUIFigure, ...
            sprintf(['Saved ROI set was drawn on a %d x %d image, but the current ' ...
            'file is %d x %d. Positions may not align. Load anyway?'], ...
            loaded.imageSize(1), loaded.imageSize(2), ...
            size(app.RefImage,1), size(app.RefImage,2)), ...
            'Size mismatch', 'Options', {'Load anyway','Cancel'}, 'DefaultOption', 2);
        if strcmp(sel, 'Cancel')
            return;
        end
    end

    app.ClearROIsButtonPushed([]);

    nROIs = numel(loaded.roiGeometry);
    for r = 1:nROIs
        geom = loaded.roiGeometry{r};
        h = app.local_drawROIFromGeometry(geom, r);
        mask = createMask(h, app.RefImage);
        app.ROIMasks{end+1} = mask;
        app.ROIGeometry{end+1} = geom;
        app.ROIHandlesOverlay = [app.ROIHandlesOverlay, h];
    end
    app.ROIListBox.Items = arrayfun(@(r) sprintf('ROI %d', r), 1:nROIs, 'UniformOutput', false);

    uialert(app.CalciumAnalysisUIFigure, sprintf('%d ROI(s) loaded. Click "Save ROIs" to extract traces for this file.', nROIs), ...
        'ROIs loaded', 'Icon', 'success');

        end

        % Button pushed function: CreateSummaryFigureButton
        function CreateSummaryFigureButtonPushed(app, event)
            if isempty(app.dFF0) || isempty(app.ROIMasks)
        uialert(app.CalciumAnalysisUIFigure, 'Save ROIs and compute deltaF/F0 first.', 'Nothing to plot');
        return;
    end

    nROIs = numel(app.ROIMasks);
    colors = lines(nROIs);
    t = (0:app.NFrames-1)';

    figSummary = figure('Name', 'ROI Summary', 'Color', 'w', 'Position', [100 100 1100 480]);

    % Left panel: ROI outlines on max projection
    ax1 = subplot(1, 2, 1, 'Parent', figSummary);
    imagesc(ax1, app.RefImage); axis(ax1, 'image'); colormap(ax1, 'gray'); hold(ax1, 'on');
    for r = 1:nROIs
        boundary = bwboundaries(app.ROIMasks{r});
        for b = 1:numel(boundary)
            plot(ax1, boundary{b}(:,2), boundary{b}(:,1), 'Color', colors(r,:), 'LineWidth', 2);
        end
        stats = regionprops(app.ROIMasks{r}, 'Centroid');
        text(ax1, stats.Centroid(1), stats.Centroid(2), sprintf('%d', r), ...
            'Color', colors(r,:), 'FontWeight', 'bold', 'FontSize', 12);
    end
    hold(ax1, 'off');
    title(ax1, 'ROI locations');

    % Right panel: dFF0 traces, same colors
    ax2 = subplot(1, 2, 2, 'Parent', figSummary); hold(ax2, 'on');
    for r = 1:nROIs
        plot(ax2, t, app.dFF0(:, r), 'Color', colors(r,:), 'LineWidth', 1.4);
    end
    hold(ax2, 'off');
    xlabel(ax2, 'Frame'); ylabel(ax2, '\DeltaF/F_0');
    legend(ax2, arrayfun(@(r) sprintf('ROI %d', r), 1:nROIs, 'UniformOutput', false), ...
        'Location', 'best');
    title(ax2, '\DeltaF/F_0 traces');

    [fileName, filePath] = uiputfile({'*.png';'*.pdf';'*.tif'}, 'Save summary figure as', ...
        fullfile(app.local_getWorkingDir(), 'ROI_summary.png'));
    if ~isequal(fileName, 0)
        exportgraphics(figSummary, fullfile(filePath, fileName), 'Resolution', 300);
        uialert(app.CalciumAnalysisUIFigure, sprintf('Saved to %s', fullfile(filePath, fileName)), ...
            'Saved', 'Icon', 'success');
    end
        end

        % Button pushed function: CreateStackedFigureButton
        function CreateStackedFigureButtonPushed(app, event)
            if isempty(app.dFF0)
        uialert(app.CalciumAnalysisUIFigure, 'Save ROIs and compute deltaF/F0 first.', 'Nothing to plot');
        return;
    end

    nROIs = size(app.dFF0, 2);
    colors = lines(nROIs);
    t = (0:app.NFrames-1)';

    % Determine a consistent vertical spacing based on typical trace amplitude,
    % using a robust range (1st-99th percentile) so a single outlier spike
    % doesn't blow out the spacing for every trace.
    traceRanges = zeros(nROIs, 1);
    for r = 1:nROIs
        lo = prctile(app.dFF0(:, r), 1);
        hi = prctile(app.dFF0(:, r), 99);
        traceRanges(r) = hi - lo;
    end
    spacing = 1.3 * max(traceRanges);
    if spacing <= 0 || isnan(spacing)
        spacing = 1; % fallback for degenerate/flat data
    end

    figStacked = figure('Name', 'Stacked dFF0 Traces', 'Color', 'w', ...
        'Position', [100 100 900 max(400, 90*nROIs)]);
    ax = axes('Parent', figStacked); hold(ax, 'on');

    for r = 1:nROIs
        offset = (r - 1) * spacing;
        plot(ax, t, app.dFF0(:, r) + offset, 'Color', colors(r,:), 'LineWidth', 1.3);
        text(ax, t(1) - 0.02*range(t), offset, sprintf('%d', r), ...
            'Color', colors(r,:), 'FontWeight', 'bold', 'HorizontalAlignment', 'right', ...
            'FontSize', 10);
    end

    % Scale bar: vertical line representing 0.1 (10%) dFF0, placed at bottom right
    scaleBarValue = round(spacing / 4, 2, 'significant');
    if scaleBarValue <= 0
        scaleBarValue = 0.1;
    end
    xBar = t(end) + 0.03*range(t);
    yBarBase = -spacing * 0.4;
    plot(ax, [xBar xBar], [yBarBase, yBarBase + scaleBarValue], 'k-', 'LineWidth', 2);
    text(ax, xBar + 0.01*range(t), yBarBase + scaleBarValue/2, ...
        sprintf('%.2g \\DeltaF/F_0', scaleBarValue), ...
        'Rotation', 90, 'HorizontalAlignment', 'center', 'FontSize', 9);

    hold(ax, 'off');
    ax.YAxis.Visible = 'off';   % offset values are arbitrary once stacked
    xlim(ax, [t(1) - 0.06*range(t), t(end) + 0.08*range(t)]);
    xlabel(ax, 'Frame');
    title(ax, 'Stacked \DeltaF/F_0 traces');
    box(ax, 'off');

    [fileName, filePath] = uiputfile({'*.png';'*.pdf';'*.tif'}, 'Save stacked figure as', ...
        fullfile(app.local_getWorkingDir(), 'ROI_stacked_traces.png'));
    if ~isequal(fileName, 0)
        exportgraphics(figStacked, fullfile(filePath, fileName), 'Resolution', 300);
        uialert(app.CalciumAnalysisUIFigure, sprintf('Saved to %s', fullfile(filePath, fileName)), ...
            'Saved', 'Icon', 'success');
    end
        end

        % Button pushed function: AddConditionFileButton
        function AddConditionFileButtonPushed(app, event)
         if isempty(app.ROIMasks)
        uialert(app.CalciumAnalysisUIFigure, ...
            'Define and save ROIs (via the ROI Selector tab) before adding condition files.', ...
            'No ROIs defined');
        return;
    end

    [fileName, filePath] = uigetfile({'*.tif;*.tiff','TIFF files'}, ...
        'Select condition TIF file', app.local_getWorkingDir());
    if isequal(fileName, 0)
        return;
    end
    fullFilePath = fullfile(filePath, fileName);

    label = strtrim(app.ConditionLabelEditField.Value);
    if isempty(label)
        label = sprintf('Condition %d', numel(app.ConditionLabels) + 1);
    end

    d = uiprogressdlg(app.CalciumAnalysisUIFigure, 'Title', 'Processing', ...
        'Message', sprintf('Loading %s...', fileName), 'Indeterminate', 'on');

    try
        correctedStack = app.local_loadAndProcessFileForComparison(fullFilePath);
    catch ME
        close(d);
        uialert(app.CalciumAnalysisUIFigure, sprintf('Failed to process file: %s', ME.message), 'Error');
        return;
    end

    imgSize = [size(correctedStack,1), size(correctedStack,2)];
    maskSize = size(app.ROIMasks{1});
    if ~isequal(imgSize, maskSize)
        close(d);
        uialert(app.CalciumAnalysisUIFigure, sprintf(['This file is %d x %d, but the current ROI set was ' ...
            'drawn on a %d x %d image. Frame dimensions must match to reuse ROIs.'], ...
            imgSize(1), imgSize(2), maskSize(1), maskSize(2)), 'Size mismatch');
        return;
    end

    maxProjThis = max(correctedStack, [], 3);
    isFirstCondition = isempty(app.ConditionMaxProj);
    shiftXY = [0 0];

    if ~isFirstCondition && app.EnableRegistrationCheckBox.Value
        d.Message = 'Registering to baseline...';
        [correctedStack, shiftXY] = app.local_registerToBaseline(correctedStack, ...
            maxProjThis, app.ConditionMaxProj{1});
        maxProjThis = max(correctedStack, [], 3);

        if max(abs(shiftXY)) > 50
            uialert(app.CalciumAnalysisUIFigure, sprintf(['Estimated shift for "%s" is %d x %d pixels — ' ...
                'this is large and may indicate registration failed (e.g. too little overlap ' ...
                'or genuinely different field of view). Check "Show Max Projections" to verify ' ...
                'alignment before trusting these results.'], label, shiftXY(1), shiftXY(2)), ...
                'Large shift detected', 'Icon', 'warning');
        end
    elseif ~isFirstCondition
        shiftXY = [NaN NaN]; % registration disabled by user
    end

    d.Message = 'Extracting ROI traces...';
    nFramesLocal = size(correctedStack, 3);
    nROIs = numel(app.ROIMasks);
    traces = zeros(nFramesLocal, nROIs);
    for r = 1:nROIs
        mask = app.ROIMasks{r};
        for k = 1:nFramesLocal
            frame = correctedStack(:,:,k);
            traces(k, r) = mean(frame(mask));
        end
    end

    if isempty(app.ConditionF0)
        % First file added = baseline reference; F0 locked in here and reused
        % for every condition added afterward (shared-F0 approach).
        nBaseline = round(app.BaselineframestoaverageforF0EditField.Value);
        nBaseline = max(1, min(nBaseline, nFramesLocal));
        app.ConditionF0 = mean(traces(1:nBaseline, :), 1)'; % nROI x 1
    end

    F0 = app.ConditionF0;
    dFF0 = (traces - F0') ./ F0';
    meanDFF0 = mean(dFF0, 1)';

    app.ConditionLabels{end+1} = label;
    if isempty(app.ConditionMeanDFF0)
        app.ConditionMeanDFF0 = meanDFF0;
    else
        app.ConditionMeanDFF0(:, end+1) = meanDFF0;
    end
    app.ConditionRawTraces{end+1} = traces;
    app.ConditionMaxProj{end+1} = maxProjThis;
    app.ConditionShiftXY(end+1, :) = shiftXY;

    app.local_refreshComparisonDisplay();
    app.ConditionLabelEditField.Value = '';

    close(d);
        end

        % Button pushed function: ClearConditionsButton
        function ClearConditionsButtonPushed(app, event)
            app.ConditionLabels = {};
    app.ConditionMeanDFF0 = [];
    app.ConditionF0 = [];
    app.ConditionRawTraces = {};
    app.ComparisonUITable.Data = {};
    app.ComparisonUITable.ColumnName = {};
    cla(app.UIAxes6);
    title(app.UIAxes6, 'Mean \DeltaF/F_0 across conditions');
        end

        % Button pushed function: SaveComparisontoExcelButton
        function SaveComparisontoExcelButtonPushed(app, event)
           if isempty(app.ConditionMeanDFF0)
        uialert(app.CalciumAnalysisUIFigure, 'No comparison data to export yet.', 'Nothing to save');
        return;
    end
    [fileName, filePath] = uiputfile('*.xlsx', 'Save comparison as', ...
        fullfile(app.local_getWorkingDir(), 'ROI_comparison.xlsx'));
    if isequal(fileName, 0)
        return;
    end
    nROIs = size(app.ConditionMeanDFF0, 1);
    roiNames = arrayfun(@(r) sprintf('ROI_%d', r), (1:nROIs)', 'UniformOutput', false);
    condNames = matlab.lang.makeValidName(app.ConditionLabels);

    T = array2table(app.ConditionMeanDFF0, 'VariableNames', condNames);
    T = addvars(T, roiNames, 'Before', 1, 'NewVariableNames', 'ROI');
    writetable(T, fullfile(filePath, fileName), 'Sheet', 'MeanDFF0_by_Condition');

    % Also record applied registration shifts for QC/provenance
    shiftTable = table(app.ConditionLabels', app.ConditionShiftXY(:,1), app.ConditionShiftXY(:,2), ...
        'VariableNames', {'Condition','ShiftX_px','ShiftY_px'});
    writetable(shiftTable, fullfile(filePath, fileName), 'Sheet', 'RegistrationShifts');

    uialert(app.CalciumAnalysisUIFigure, sprintf('Saved to %s', fullfile(filePath, fileName)), ...
        'Export complete', 'Icon', 'success');
        end

        % Button pushed function: ShowMaxProjectionsButton
        function ShowMaxProjectionsButtonPushed(app, event)
             if isempty(app.ConditionMaxProj)
        uialert(app.CalciumAnalysisUIFigure, 'Add at least one condition file first.', 'Nothing to show');
        return;
    end

    nConditions = numel(app.ConditionMaxProj);
    nROIs = numel(app.ROIMasks);
    colors = lines(max(nROIs,1));

    % Shared intensity scaling across panels so brightness differences are real,
    % not just artifacts of independent auto-scaling per panel.
    allPixels = cellfun(@(im) im(:), app.ConditionMaxProj, 'UniformOutput', false);
    allPixels = vertcat(allPixels{:});
    climLow = prctile(allPixels, 1);
    climHigh = prctile(allPixels, 99.5);
    if climHigh <= climLow
        climHigh = climLow + 1;
    end

    figProj = figure('Name', 'Max Projections by Condition', 'Color', 'w', ...
        'Position', [100 100 320*nConditions + 60, 380]);

    for c = 1:nConditions
        ax = subplot(1, nConditions, c, 'Parent', figProj);
        imagesc(ax, app.ConditionMaxProj{c}, [climLow climHigh]);
        axis(ax, 'image'); colormap(ax, 'gray'); hold(ax, 'on');

        for r = 1:nROIs
            boundary = bwboundaries(app.ROIMasks{r});
            for b = 1:numel(boundary)
                plot(ax, boundary{b}(:,2), boundary{b}(:,1), 'Color', colors(r,:), 'LineWidth', 1.5);
            end
        end
        hold(ax, 'off');
        ax.XTick = []; ax.YTick = [];

        labelStr = app.ConditionLabels{c};
        if c > 1 && all(~isnan(app.ConditionShiftXY(c,:))) && any(app.ConditionShiftXY(c,:) ~= 0)
            labelStr = sprintf('%s  (shift: %d, %d px)', labelStr, ...
                app.ConditionShiftXY(c,1), app.ConditionShiftXY(c,2));
        end
        text(ax, 0.02, 0.06, labelStr, 'Units', 'normalized', 'Color', 'w', ...
            'FontWeight', 'bold', 'FontSize', 10, 'VerticalAlignment', 'bottom', ...
            'BackgroundColor', [0 0 0 0.4]);
    end

    [fileName, filePath] = uiputfile({'*.png';'*.pdf';'*.tif'}, 'Save max projections figure as', ...
        fullfile(app.local_getWorkingDir(), 'Condition_max_projections.png'));
    if ~isequal(fileName, 0)
        exportgraphics(figProj, fullfile(filePath, fileName), 'Resolution', 300);
        uialert(app.CalciumAnalysisUIFigure, sprintf('Saved to %s', fullfile(filePath, fileName)), ...
            'Saved', 'Icon', 'success');
    end
        end
    end

    % Component initialization
    methods (Access = private)

        % Create UIFigure and components
        function createComponents(app)

            % Create CalciumAnalysisUIFigure and hide until all components are created
            app.CalciumAnalysisUIFigure = uifigure('Visible', 'off');
            app.CalciumAnalysisUIFigure.Position = [100 100 1039 837];
            app.CalciumAnalysisUIFigure.Name = 'Calcium Analysis';

            % Create SelectDirectoryButton
            app.SelectDirectoryButton = uibutton(app.CalciumAnalysisUIFigure, 'push');
            app.SelectDirectoryButton.ButtonPushedFcn = createCallbackFcn(app, @SelectDirectoryButtonPushed, true);
            app.SelectDirectoryButton.Position = [20 795 100 22];
            app.SelectDirectoryButton.Text = 'Select Directory';

            % Create DirectoryEditFieldLabel
            app.DirectoryEditFieldLabel = uilabel(app.CalciumAnalysisUIFigure);
            app.DirectoryEditFieldLabel.HorizontalAlignment = 'right';
            app.DirectoryEditFieldLabel.Position = [130 795 56 22];
            app.DirectoryEditFieldLabel.Text = 'Directory ';

            % Create DirectoryEditField
            app.DirectoryEditField = uieditfield(app.CalciumAnalysisUIFigure, 'text');
            app.DirectoryEditField.Position = [201 795 460 22];

            % Create SelectFileButton
            app.SelectFileButton = uibutton(app.CalciumAnalysisUIFigure, 'push');
            app.SelectFileButton.ButtonPushedFcn = createCallbackFcn(app, @SelectFileButtonPushed, true);
            app.SelectFileButton.Position = [21 756 99 26];
            app.SelectFileButton.Text = 'Select File';

            % Create FileEditFieldLabel
            app.FileEditFieldLabel = uilabel(app.CalciumAnalysisUIFigure);
            app.FileEditFieldLabel.HorizontalAlignment = 'right';
            app.FileEditFieldLabel.Position = [131 758 28 22];
            app.FileEditFieldLabel.Text = 'File ';

            % Create FileEditField
            app.FileEditField = uieditfield(app.CalciumAnalysisUIFigure, 'text');
            app.FileEditField.Position = [174 758 487 22];

            % Create TabGroup
            app.TabGroup = uitabgroup(app.CalciumAnalysisUIFigure);
            app.TabGroup.Position = [21 27 1010 691];

            % Create MainTab
            app.MainTab = uitab(app.TabGroup);
            app.MainTab.Title = 'Main';
            app.MainTab.ForegroundColor = [1 0 0];

            % Create UIAxes
            app.UIAxes = uiaxes(app.MainTab);
            title(app.UIAxes, 'Title')
            xlabel(app.UIAxes, 'X')
            ylabel(app.UIAxes, 'Y')
            zlabel(app.UIAxes, 'Z')
            app.UIAxes.Position = [24 170 815 474];

            % Create FrameSliderLabel
            app.FrameSliderLabel = uilabel(app.MainTab);
            app.FrameSliderLabel.HorizontalAlignment = 'right';
            app.FrameSliderLabel.Position = [202 114 43 22];
            app.FrameSliderLabel.Text = 'Frame ';

            % Create FrameSlider
            app.FrameSlider = uislider(app.MainTab);
            app.FrameSlider.ValueChangedFcn = createCallbackFcn(app, @FrameSliderValueChanged, true);
            app.FrameSlider.Position = [267 123 293 3];

            % Create PlayButton
            app.PlayButton = uibutton(app.MainTab, 'push');
            app.PlayButton.ButtonPushedFcn = createCallbackFcn(app, @PlayButtonPushed, true);
            app.PlayButton.Position = [631 123 100 22];
            app.PlayButton.Text = 'Play';

            % Create FrameNumberLabel
            app.FrameNumberLabel = uilabel(app.MainTab);
            app.FrameNumberLabel.WordWrap = 'on';
            app.FrameNumberLabel.Position = [645 90 141 22];
            app.FrameNumberLabel.Text = 'Frame: 0 / 0 ';

            % Create PlaybackFPSEditFieldLabel
            app.PlaybackFPSEditFieldLabel = uilabel(app.MainTab);
            app.PlaybackFPSEditFieldLabel.HorizontalAlignment = 'right';
            app.PlaybackFPSEditFieldLabel.Position = [748 123 80 22];
            app.PlaybackFPSEditFieldLabel.Text = 'Playback FPS';

            % Create PlaybackFPSEditField
            app.PlaybackFPSEditField = uieditfield(app.MainTab, 'numeric');
            app.PlaybackFPSEditField.Position = [843 123 100 22];
            app.PlaybackFPSEditField.Value = 5;

            % Create PhotoBleachCorrectionTab
            app.PhotoBleachCorrectionTab = uitab(app.TabGroup);
            app.PhotoBleachCorrectionTab.Title = 'PhotoBleach Correction';
            app.PhotoBleachCorrectionTab.ForegroundColor = [1 0 0];

            % Create UIAxes3
            app.UIAxes3 = uiaxes(app.PhotoBleachCorrectionTab);
            title(app.UIAxes3, 'Title')
            xlabel(app.UIAxes3, 'X')
            ylabel(app.UIAxes3, 'Y')
            zlabel(app.UIAxes3, 'Z')
            app.UIAxes3.Position = [32 348 539 300];

            % Create UIAxes4
            app.UIAxes4 = uiaxes(app.PhotoBleachCorrectionTab);
            title(app.UIAxes4, 'Title')
            xlabel(app.UIAxes4, 'X')
            ylabel(app.UIAxes4, 'Y')
            zlabel(app.UIAxes4, 'Z')
            app.UIAxes4.Position = [32 69 539 276];

            % Create BleachParamsTextAreaLabel
            app.BleachParamsTextAreaLabel = uilabel(app.PhotoBleachCorrectionTab);
            app.BleachParamsTextAreaLabel.HorizontalAlignment = 'right';
            app.BleachParamsTextAreaLabel.Position = [589 616 86 22];
            app.BleachParamsTextAreaLabel.Text = 'Bleach Params';

            % Create BleachParamsTextArea
            app.BleachParamsTextArea = uitextarea(app.PhotoBleachCorrectionTab);
            app.BleachParamsTextArea.Position = [690 519 158 121];

            % Create ROISelectorTab
            app.ROISelectorTab = uitab(app.TabGroup);
            app.ROISelectorTab.Title = 'ROI Selector';
            app.ROISelectorTab.ForegroundColor = [1 0 0];

            % Create UIAxes2
            app.UIAxes2 = uiaxes(app.ROISelectorTab);
            title(app.UIAxes2, 'Title')
            xlabel(app.UIAxes2, 'X')
            ylabel(app.UIAxes2, 'Y')
            zlabel(app.UIAxes2, 'Z')
            app.UIAxes2.Position = [1 133 697 482];

            % Create ROIListBoxLabel
            app.ROIListBoxLabel = uilabel(app.ROISelectorTab);
            app.ROIListBoxLabel.HorizontalAlignment = 'right';
            app.ROIListBoxLabel.Position = [739 287 26 22];
            app.ROIListBoxLabel.Text = 'ROI';

            % Create ROIListBox
            app.ROIListBox = uilistbox(app.ROISelectorTab);
            app.ROIListBox.Position = [780 48 149 261];

            % Create ROISelectorPanel
            app.ROISelectorPanel = uipanel(app.ROISelectorTab);
            app.ROISelectorPanel.BorderColor = [0.651 0.651 0.651];
            app.ROISelectorPanel.HighlightColor = [0.651 0.651 0.651];
            app.ROISelectorPanel.Title = 'ROI Selector';
            app.ROISelectorPanel.BackgroundColor = [0.9412 0.9412 0.9412];
            app.ROISelectorPanel.Position = [713 344 282 304];

            % Create AddROIButton
            app.AddROIButton = uibutton(app.ROISelectorPanel, 'push');
            app.AddROIButton.ButtonPushedFcn = createCallbackFcn(app, @AddROIButtonPushed, true);
            app.AddROIButton.BackgroundColor = [0.0667 0.4431 0.7451];
            app.AddROIButton.FontSize = 18;
            app.AddROIButton.FontWeight = 'bold';
            app.AddROIButton.FontColor = [0 0 0];
            app.AddROIButton.Tooltip = {'Add and ROI of the selected shape. Repeat for multiple ROIs'};
            app.AddROIButton.Position = [72 200 144 30];
            app.AddROIButton.Text = 'Add ROI';

            % Create SaveROIsButton
            app.SaveROIsButton = uibutton(app.ROISelectorPanel, 'push');
            app.SaveROIsButton.ButtonPushedFcn = createCallbackFcn(app, @SaveROIsButtonPushed, true);
            app.SaveROIsButton.FontWeight = 'bold';
            app.SaveROIsButton.Tooltip = {'Save current ROIs for analyzing current file on deltaF/F0 tab'};
            app.SaveROIsButton.Position = [92 141 100 22];
            app.SaveROIsButton.Text = 'Save ROIs';

            % Create SaveROISetButton
            app.SaveROISetButton = uibutton(app.ROISelectorPanel, 'push');
            app.SaveROISetButton.ButtonPushedFcn = createCallbackFcn(app, @SaveROISetButtonPushed, true);
            app.SaveROISetButton.FontWeight = 'bold';
            app.SaveROISetButton.Tooltip = {'Save all current ROIs to a .mat file for loading on to other files.'};
            app.SaveROISetButton.Position = [92 102 100 22];
            app.SaveROISetButton.Text = 'Save ROI Set';

            % Create LoadROISetButton
            app.LoadROISetButton = uibutton(app.ROISelectorPanel, 'push');
            app.LoadROISetButton.ButtonPushedFcn = createCallbackFcn(app, @LoadROISetButtonPushed, true);
            app.LoadROISetButton.FontWeight = 'bold';
            app.LoadROISetButton.Tooltip = {'Load a previously saved ROI set (.mat file)'};
            app.LoadROISetButton.Position = [94 64 100 22];
            app.LoadROISetButton.Text = 'Load ROI Set';

            % Create ROIShapeDropDownLabel
            app.ROIShapeDropDownLabel = uilabel(app.ROISelectorPanel);
            app.ROIShapeDropDownLabel.HorizontalAlignment = 'right';
            app.ROIShapeDropDownLabel.Position = [51 251 64 22];
            app.ROIShapeDropDownLabel.Text = 'ROI Shape';

            % Create ROIShapeDropDown
            app.ROIShapeDropDown = uidropdown(app.ROISelectorPanel);
            app.ROIShapeDropDown.Items = {'Polygon', 'Circle', 'Freehand'};
            app.ROIShapeDropDown.Position = [130 251 100 22];
            app.ROIShapeDropDown.Value = 'Polygon';

            % Create ClearROIsButton
            app.ClearROIsButton = uibutton(app.ROISelectorPanel, 'push');
            app.ClearROIsButton.ButtonPushedFcn = createCallbackFcn(app, @ClearROIsButtonPushed, true);
            app.ClearROIsButton.FontAngle = 'italic';
            app.ClearROIsButton.FontColor = [1 0 0];
            app.ClearROIsButton.Tooltip = {'Clear all current ROIs.'};
            app.ClearROIsButton.Position = [94 19 100 22];
            app.ClearROIsButton.Text = 'Clear ROIs';

            % Create deltaFF0Tab
            app.deltaFF0Tab = uitab(app.TabGroup);
            app.deltaFF0Tab.Title = 'deltaF/F0';
            app.deltaFF0Tab.ForegroundColor = [1 0 0];

            % Create UIAxes5
            app.UIAxes5 = uiaxes(app.deltaFF0Tab);
            title(app.UIAxes5, 'Title')
            xlabel(app.UIAxes5, 'X')
            ylabel(app.UIAxes5, 'Y')
            zlabel(app.UIAxes5, 'Z')
            app.UIAxes5.Position = [20 93 781 501];

            % Create BaselineframestoaverageforF0EditFieldLabel
            app.BaselineframestoaverageforF0EditFieldLabel = uilabel(app.deltaFF0Tab);
            app.BaselineframestoaverageforF0EditFieldLabel.HorizontalAlignment = 'right';
            app.BaselineframestoaverageforF0EditFieldLabel.Position = [20 618 186 22];
            app.BaselineframestoaverageforF0EditFieldLabel.Text = 'Baseline frames to average for F0';

            % Create BaselineframestoaverageforF0EditField
            app.BaselineframestoaverageforF0EditField = uieditfield(app.deltaFF0Tab, 'numeric');
            app.BaselineframestoaverageforF0EditField.ValueChangedFcn = createCallbackFcn(app, @BaselineframestoaverageforF0EditFieldValueChanged, true);
            app.BaselineframestoaverageforF0EditField.Position = [228 618 100 22];

            % Create SavetoExcelButton
            app.SavetoExcelButton = uibutton(app.deltaFF0Tab, 'push');
            app.SavetoExcelButton.ButtonPushedFcn = createCallbackFcn(app, @SavetoExcelButtonPushed, true);
            app.SavetoExcelButton.BackgroundColor = [0 1 1];
            app.SavetoExcelButton.FontSize = 14;
            app.SavetoExcelButton.FontWeight = 'bold';
            app.SavetoExcelButton.Position = [857 431 105 25];
            app.SavetoExcelButton.Text = 'Save to Excel';

            % Create CreateSummaryFigureButton
            app.CreateSummaryFigureButton = uibutton(app.deltaFF0Tab, 'push');
            app.CreateSummaryFigureButton.ButtonPushedFcn = createCallbackFcn(app, @CreateSummaryFigureButtonPushed, true);
            app.CreateSummaryFigureButton.Position = [838 524 143 22];
            app.CreateSummaryFigureButton.Text = 'Create Summary Figure';

            % Create CreateStackedFigureButton
            app.CreateStackedFigureButton = uibutton(app.deltaFF0Tab, 'push');
            app.CreateStackedFigureButton.ButtonPushedFcn = createCallbackFcn(app, @CreateStackedFigureButtonPushed, true);
            app.CreateStackedFigureButton.Position = [821 482 174 22];
            app.CreateStackedFigureButton.Text = 'Create Stacked Traces Figure';

            % Create MultiFileComparisonTab
            app.MultiFileComparisonTab = uitab(app.TabGroup);
            app.MultiFileComparisonTab.Title = 'Multi File Comparison';
            app.MultiFileComparisonTab.ForegroundColor = [1 0 0];

            % Create UIAxes6
            app.UIAxes6 = uiaxes(app.MultiFileComparisonTab);
            title(app.UIAxes6, 'Title')
            xlabel(app.UIAxes6, 'X')
            ylabel(app.UIAxes6, 'Y')
            zlabel(app.UIAxes6, 'Z')
            app.UIAxes6.Position = [24 107 547 397];

            % Create ConditionLabelEditFieldLabel
            app.ConditionLabelEditFieldLabel = uilabel(app.MultiFileComparisonTab);
            app.ConditionLabelEditFieldLabel.HorizontalAlignment = 'right';
            app.ConditionLabelEditFieldLabel.Position = [20 626 88 22];
            app.ConditionLabelEditFieldLabel.Text = 'Condition Label';

            % Create ConditionLabelEditField
            app.ConditionLabelEditField = uieditfield(app.MultiFileComparisonTab, 'text');
            app.ConditionLabelEditField.Tooltip = {'Optional-add condition (Control, Drug 1, Drug 2, etc)'};
            app.ConditionLabelEditField.Position = [123 616 224 32];

            % Create AddConditionFileButton
            app.AddConditionFileButton = uibutton(app.MultiFileComparisonTab, 'push');
            app.AddConditionFileButton.ButtonPushedFcn = createCallbackFcn(app, @AddConditionFileButtonPushed, true);
            app.AddConditionFileButton.Tooltip = {'Add a file corresponding to condition/treatment'};
            app.AddConditionFileButton.Position = [362 621 113 22];
            app.AddConditionFileButton.Text = 'Add Condition File';

            % Create ClearConditionsButton
            app.ClearConditionsButton = uibutton(app.MultiFileComparisonTab, 'push');
            app.ClearConditionsButton.ButtonPushedFcn = createCallbackFcn(app, @ClearConditionsButtonPushed, true);
            app.ClearConditionsButton.Tooltip = {'Clear all conditions'};
            app.ClearConditionsButton.Position = [487 621 103 22];
            app.ClearConditionsButton.Text = 'Clear Conditions';

            % Create ComparisonUITable
            app.ComparisonUITable = uitable(app.MultiFileComparisonTab);
            app.ComparisonUITable.ColumnName = {'Column 1'; 'Column 2'; 'Column 3'; 'Column 4'};
            app.ComparisonUITable.RowName = {};
            app.ComparisonUITable.Position = [641 121 354 369];

            % Create SaveComparisontoExcelButton
            app.SaveComparisontoExcelButton = uibutton(app.MultiFileComparisonTab, 'push');
            app.SaveComparisontoExcelButton.ButtonPushedFcn = createCallbackFcn(app, @SaveComparisontoExcelButtonPushed, true);
            app.SaveComparisontoExcelButton.BackgroundColor = [0 1 1];
            app.SaveComparisontoExcelButton.FontSize = 18;
            app.SaveComparisontoExcelButton.FontWeight = 'bold';
            app.SaveComparisontoExcelButton.Position = [712 64 243 30];
            app.SaveComparisontoExcelButton.Text = 'Save Comparison to Excel';

            % Create EnableRegistrationCheckBox
            app.EnableRegistrationCheckBox = uicheckbox(app.MultiFileComparisonTab);
            app.EnableRegistrationCheckBox.Tooltip = {'Simple x-y registration of images'};
            app.EnableRegistrationCheckBox.Text = 'Enable Registration (translation)';
            app.EnableRegistrationCheckBox.Position = [377 593 194 22];

            % Create ShowMaxProjectionsButton
            app.ShowMaxProjectionsButton = uibutton(app.MultiFileComparisonTab, 'push');
            app.ShowMaxProjectionsButton.ButtonPushedFcn = createCallbackFcn(app, @ShowMaxProjectionsButtonPushed, true);
            app.ShowMaxProjectionsButton.Tooltip = {'Show max projections of selected conditions (will save  as .PNG)'};
            app.ShowMaxProjectionsButton.Position = [598 621 133 22];
            app.ShowMaxProjectionsButton.Text = 'Show Max Projections';

            % Create InitialFramestoExcludeEditFieldLabel
            app.InitialFramestoExcludeEditFieldLabel = uilabel(app.CalciumAnalysisUIFigure);
            app.InitialFramestoExcludeEditFieldLabel.HorizontalAlignment = 'right';
            app.InitialFramestoExcludeEditFieldLabel.Position = [187 729 136 22];
            app.InitialFramestoExcludeEditFieldLabel.Text = 'Initial Frames to Exclude';

            % Create InitialFramestoExcludeEditField
            app.InitialFramestoExcludeEditField = uieditfield(app.CalciumAnalysisUIFigure, 'numeric');
            app.InitialFramestoExcludeEditField.Tooltip = {'Optional frame exclusion, set # of frames to exclude from beginning of file'};
            app.InitialFramestoExcludeEditField.Position = [328 729 40 22];

            % Create SmoothingkernelEditFieldLabel
            app.SmoothingkernelEditFieldLabel = uilabel(app.CalciumAnalysisUIFigure);
            app.SmoothingkernelEditFieldLabel.HorizontalAlignment = 'right';
            app.SmoothingkernelEditFieldLabel.Position = [382 729 98 22];
            app.SmoothingkernelEditFieldLabel.Text = 'Smoothing kernel';

            % Create SmoothKernelEditField
            app.SmoothKernelEditField = uieditfield(app.CalciumAnalysisUIFigure, 'numeric');
            app.SmoothKernelEditField.Tooltip = {'Simple smoothing for display; default 3, must be an odd #'};
            app.SmoothKernelEditField.Position = [499 729 64 22];
            app.SmoothKernelEditField.Value = 3;

            % Create LoadProcessButton
            app.LoadProcessButton = uibutton(app.CalciumAnalysisUIFigure, 'push');
            app.LoadProcessButton.ButtonPushedFcn = createCallbackFcn(app, @LoadProcessButtonPushed, true);
            app.LoadProcessButton.BackgroundColor = [0 1 0];
            app.LoadProcessButton.FontSize = 18;
            app.LoadProcessButton.FontWeight = 'bold';
            app.LoadProcessButton.Position = [751 727 156 30];
            app.LoadProcessButton.Text = 'Load & Process ';

            % Show the figure after all components are created
            app.CalciumAnalysisUIFigure.Visible = 'on';
        end
    end

    % App creation and deletion
    methods (Access = public)

        % Construct app
        function app = CalciumROI_exported

            % Create UIFigure and components
            createComponents(app)

            % Register the app with App Designer
            registerApp(app, app.CalciumAnalysisUIFigure)

            % Execute the startup function
            runStartupFcn(app, @startupFcn)

            if nargout == 0
                clear app
            end
        end

        % Code that executes before app deletion
        function delete(app)

            % Delete UIFigure when app is deleted
            delete(app.CalciumAnalysisUIFigure)
        end
    end
end