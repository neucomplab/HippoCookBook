function summary = importRecordings(inputFolder, outputFolder, varargin)
% Import Open Ephys recordings into the lab folder structure, or reorganize
% recordings that were copied as raw Open Ephys folders.
%
%   subject\subject_YYMMDD_sessN\subject_YYMMDD_HHMMSS\amplifier.dat, ...
%
% One session = one recording day. Sessions are numbered by date. Every
% Open Ephys recording (experimentN\recordingM) becomes one folder, named
% with its start time (local time, from sync_messages.txt).
%
% Session numbers always follow the date order. A day earlier than existing
% sessions gets a free number between its neighbours (e.g. sess8 between sess7
% and sess9); if there is none, its recordings are skipped.
%
% Recordings that lost structure.oebin and sync_messages.txt (only
% continuous.dat left) are also imported. Their start time is taken from the
% Open Ephys folder name (yyyy-mm-dd_hh-mm-ss), so it is approximate (later
% recordings of the same folder get +1 s each). They are skipped if an
% amplifier.dat of the same size is already in that day's session.
%
% USAGE
%   importRecordings(inputFolder, outputFolder)            % copy from an SSD / network drive
%   importRecordings(subjectFolder, subjectFolder)         % reorganize in place (files are moved)
%   importRecordings(..., 'dryRun', true)                  % show what would be done, change nothing
%
% INPUT
%   inputFolder     Folder(s) with Open Ephys recordings (yyyy-mm-dd_hh-mm-ss\Record Node...).
%                       Char or cell of chars. Searched recursively.
%   outputFolder    Subject folder in the analysis computer (e.g. Z:\...\trauma5).
%
% <OPTIONAL>
%   subjectName     Default: name of outputFolder.
%   dryRun          Print the plan without copying/moving anything. Default false.
%   move            Move files instead of copying. Default: true only when
%                       inputFolder and outputFolder are the same folder.
%   growingCheck    Seconds to wait to detect recordings still being written
%                       (skipped). 0 to disable. Default 3.
%
% OUTPUT
%   summary         Table with one row per recording found and what was done.
%
% Files written per recording (names compatible with updateExpFolder_temp):
%   amplifier.dat, sample_numbers_amplifier.npy, timestamps_amplifier.npy,
%   structure.oebin, sync_messages.txt, settings.xml, continuous.xml,
%   states_TTL.npy, timestamps_TTL.npy, full_words_TTL.npy, sample_numbers_TTL.npy (if TTL),
%   text/timestamps/sample_numbers_messages.npy (MessageCenter), continuous.nrs,
%   tracking / doric / uLED files (if present), and .import_complete when done.
% A global.xml is created in the subject folder if missing (from any xml in
% the input folder).
%
% NCL 2026. Replaces updateExpFolder_temp (Pablo Abad, NCL 2024) and
% updateExpFolder (Manu Valero, BuzsakiLab 2019).

p = inputParser;
addParameter(p, 'subjectName', '', @ischar);
addParameter(p, 'dryRun', false, @islogical);
addParameter(p, 'move', [], @(x) isempty(x) || islogical(x));
addParameter(p, 'growingCheck', 3, @isnumeric);
parse(p, varargin{:});
dryRun = p.Results.dryRun;

if ~iscell(inputFolder), inputFolder = {inputFolder}; end
inputFolder = cellfun(@(f) char(java.io.File(f).getCanonicalPath()), inputFolder, 'UniformOutput', false);
if ~isfolder(outputFolder)
    if dryRun, fprintf('Output folder %s will be created.\n', outputFolder);
    else, mkdir(outputFolder); end
end
outputFolder = char(java.io.File(outputFolder).getCanonicalPath());
[~, subject] = fileparts(outputFolder);
if ~isempty(p.Results.subjectName), subject = p.Results.subjectName; end
doMove = p.Results.move;
if isempty(doMove), doMove = any(strcmpi(inputFolder, outputFolder)); end
if doMove, action = 'move'; actionDone = 'moved'; else, action = 'copy'; actionDone = 'copied'; end

%% 1. Find Open Ephys recordings (experimentN\recordingM folders with structure.oebin)
recs = struct('source', {}, 'node', {}, 'experiment', {}, 'start', {}, 'datOnly', {}, 'streamFolder', {}, 'datBytes', {});
for ff = 1:numel(inputFolder)
    oebin = dir(fullfile(inputFolder{ff}, '**', 'structure.oebin'));
    for kk = 1:numel(oebin)
        tok = regexp(oebin(kk).folder, '[\\/]experiment(\d+)[\\/]recording\d+$', 'tokens', 'once');
        if isempty(tok), continue; end          % already imported folders also have a structure.oebin
        r.source = oebin(kk).folder;
        r.node = fileparts(fileparts(r.source));
        r.experiment = str2double(tok{1});
        r.start = recordingStart(r.source);
        r.datOnly = false; r.streamFolder = ''; r.datBytes = 0;
        recs(end+1) = r; %#ok<AGROW>
    end
    % recordings with only continuous.dat left: start time from the Open Ephys folder name
    dats = dir(fullfile(inputFolder{ff}, '**', 'continuous', '*', 'continuous.dat'));
    for kk = 1:numel(dats)
        recFolder = fileparts(fileparts(dats(kk).folder));
        tok = regexp(recFolder, '[\\/]experiment(\d+)[\\/]recording\d+$', 'tokens', 'once');
        if isempty(tok) || isfile(fullfile(recFolder, 'structure.oebin')), continue; end
        if any(strcmp({recs.source}, recFolder))
            warning('importRecordings:streams', 'Several continuous.dat in %s; only %s is imported.', recFolder, recs(strcmp({recs.source}, recFolder)).streamFolder);
            continue
        end
        r.source = recFolder;
        r.node = fileparts(fileparts(recFolder));
        r.experiment = str2double(tok{1});
        [~, oeName] = fileparts(fileparts(r.node));
        if isempty(regexp(oeName, '^\d{4}-\d{2}-\d{2}_\d{2}-\d{2}-\d{2}$', 'once'))
            warning('importRecordings:noTime', 'No structure.oebin/sync_messages.txt and no date in the folder name, skipped: %s', recFolder);
            continue
        end
        r.start = datetime(oeName, 'InputFormat', 'yyyy-MM-dd_HH-mm-ss');
        r.datOnly = true; r.streamFolder = dats(kk).folder; r.datBytes = dats(kk).bytes;
        recs(end+1) = r; %#ok<AGROW>
    end
end
if isempty(recs)
    fprintf('No Open Ephys recordings found in %s\n', strjoin(inputFolder, ', '));
    summary = table(); return
end
[~, order] = sort({recs.source}); recs = recs(order);       % same start: experiment/recording order
[~, order] = sort([recs.start]); recs = recs(order);
for ii = 2:numel(recs)      % recordings without sync_messages share the folder time: +1 s each
    if recs(ii).datOnly && recs(ii).start <= recs(ii-1).start
        recs(ii).start = recs(ii-1).start + seconds(1);
    end
end

%% 2. Recordings still being written
growing = false(1, numel(recs));
if p.Results.growingCheck > 0
    sz1 = arrayfun(@(r) datSize(r.source), recs);
    pause(p.Results.growingCheck);
    sz2 = arrayfun(@(r) datSize(r.source), recs);
    growing = sz1 ~= sz2;
end

%% 3. Sessions: existing ones in the output folder, new days numbered by date
sess = dir(fullfile(outputFolder, [subject '_*_sess*']));
sess = sess([sess.isdir]);
sessDay = cell(1, 0); sessNum = zeros(1, 0);
for kk = 1:numel(sess)
    tok = regexp(sess(kk).name, ['^' regexptranslate('escape', subject) '_(\d{6})_sess(\d+)$'], 'tokens', 'once');
    if ~isempty(tok), sessDay{end+1} = tok{1}; sessNum(end+1) = str2double(tok{2}); end %#ok<AGROW>
end

n = numel(recs);
status = repmat({''}, n, 1); destination = repmat({''}, n, 1);
recName = cell(n, 1); dayStr = cell(n, 1);
for ii = 1:n
    dayStr{ii} = char(recs(ii).start, 'yyMMdd');
    recName{ii} = sprintf('%s_%s_%s', subject, dayStr{ii}, char(recs(ii).start, 'HHmmss'));
    s = find(strcmp(sessDay, dayStr{ii}), 1);
    if isempty(s)
        % numbers follow the date order (yymmdd sorts as text): next number after the previous day
        num = max([0 sessNum(string(sessDay) < string(dayStr{ii}))]) + 1;
        nextNum = min(sessNum(string(sessDay) > string(dayStr{ii})));
        if ~isempty(nextNum) && num >= nextNum
            status{ii} = sprintf('skipped: no free session number for day %s (sess%d is the next day)', dayStr{ii}, nextNum);
            continue
        end
        sessDay{end+1} = dayStr{ii}; sessNum(end+1) = num; %#ok<AGROW>
        s = numel(sessDay);
    end
    sessFolder = fullfile(outputFolder, sprintf('%s_%s_sess%d', subject, dayStr{ii}, sessNum(s)));
    destination{ii} = fullfile(sessFolder, recName{ii});
    if isfile(fullfile(destination{ii}, '.import_complete'))
        status{ii} = 'already imported';
    elseif recs(ii).datOnly && ~isempty(sameSize(sessFolder, recs(ii).datBytes))
        status{ii} = ['skipped: same size as ' sameSize(sessFolder, recs(ii).datBytes) ' (probably already imported)'];
    elseif growing(ii)
        status{ii} = 'skipped: still recording (.dat is growing)';
    elseif isfolder(destination{ii})
        status{ii} = ['incomplete before, ' action ' again'];
    else
        status{ii} = action;
    end
end
if numel(unique(recName)) < n
    error('Two recordings start in the same second; folder names would collide.');
end

%% 4. Plan
fprintf('\n%s: %d recording(s) found, files will be %s\n', subject, n, actionDone);
for ii = 1:n
    dest = '-';
    if ~isempty(destination{ii}), dest = erase(destination{ii}, [outputFolder filesep]); end
    note = ''; if recs(ii).datOnly, note = '  [only continuous.dat: time from folder name]'; end
    fprintf('  %s  %-45s <- %s\n      %s%s\n', char(recs(ii).start, 'yyyy-MM-dd HH:mm:ss'), dest, ...
        erase(recs(ii).source, [fileparts(fileparts(recs(ii).node)) filesep]), status{ii}, note);
end
if dryRun
    fprintf('Dry run: nothing was changed.\n');
    summary = makeSummary();
    return
end

%% 5. Copy / move
xmlDone = isfile(fullfile(outputFolder, 'global.xml'));
for ii = 1:n
    if ~any(strcmp(status{ii}, {action, ['incomplete before, ' action ' again']})), continue; end
    fprintf('\n[%d/%d] %s\n', ii, n, recName{ii});
    try
        transferRecording(recs(ii), destination{ii}, doMove);
        status{ii} = [action ' done'];
        if ~xmlDone, xmlDone = makeGlobalXml(recs(ii), outputFolder); end
    catch ME
        status{ii} = ['FAILED: ' ME.message];
        warning('importRecordings:failed', '%s: %s', recName{ii}, ME.message);
    end
end
if ~xmlDone
    warning('importRecordings:noXml', 'No xml found for %s. Add a global.xml to the subject folder.', subject);
end
if doMove
    left = 0;
    oeFolders = unique(cellfun(@fileparts, {recs.node}, 'UniformOutput', false));
    for kk = 1:numel(oeFolders)
        d = dir(fullfile(oeFolders{kk}, '**', '*')); left = left + sum(~[d.isdir]);
    end
    fprintf('\nOriginal Open Ephys folders were not deleted. Files left in them (settings, not imported): %d\n', left);
end
summary = makeSummary();

    function T = makeSummary()
        T = table(recName, [recs.start]', {recs.source}', destination, status, ...
            'VariableNames', {'recording', 'start', 'source', 'destination', 'status'});
    end
end

%% ------------------------------------------------------------------------
function t = recordingStart(recFolder)
% Start time of a recording in local time, from sync_messages.txt
txt = fileread(fullfile(recFolder, 'sync_messages.txt'));
tok = regexp(txt, 'Software Time \(milliseconds since midnight Jan 1st 1970 UTC\):\s*(\d+)', 'tokens', 'once');
if isempty(tok)
    error('importRecordings:noStart', 'No start time in %s', fullfile(recFolder, 'sync_messages.txt'));
end
t = datetime(str2double(tok{1})/1000, 'ConvertFrom', 'posixtime', 'TimeZone', 'UTC');
t.TimeZone = 'local';
t.TimeZone = '';                           % plain local time
end

function name = sameSize(sessFolder, bytes)
% name of a recording in sessFolder whose amplifier.dat has this size ('' if none)
name = '';
d = dir(fullfile(sessFolder, '*', 'amplifier.dat'));
d = d([d.bytes] == bytes);
if ~isempty(d), [~, name] = fileparts(d(1).folder); end
end

function s = datSize(recFolder)
d = dir(fullfile(recFolder, 'continuous', '*', 'continuous.dat'));
s = sum([d.bytes]);
end

function transferRecording(r, dest, doMove)
if r.datOnly
    streamFolder = r.streamFolder;
else
    info = jsondecode(fileread(fullfile(r.source, 'structure.oebin')));
    cont = info.continuous;
    if iscell(cont), cont = cont{1}; end
    if numel(cont) > 1
        warning('importRecordings:streams', '%d continuous streams in %s; only the first (%s) is imported.', ...
            numel(cont), r.source, cont(1).folder_name);
    end
    streamFolder = fullfile(r.source, 'continuous', strip(cont(1).folder_name, 'right', '/'));
end
if ~isfile(fullfile(streamFolder, 'continuous.dat'))
    error('Missing continuous.dat in %s', streamFolder);
end
if ~isfolder(dest), mkdir(dest); end

% [source, destination name, required, always copy (shared by several recordings)]
files = {fullfile(streamFolder, 'continuous.dat'), 'amplifier.dat', true, false
    fullfile(streamFolder, 'sample_numbers.npy'), 'sample_numbers_amplifier.npy', false, false
    fullfile(streamFolder, 'timestamps.npy'), 'timestamps_amplifier.npy', false, false
    fullfile(streamFolder, 'continuous.xml'), 'continuous.xml', false, false
    fullfile(streamFolder, 'continuous.nrs'), 'continuous.nrs', false, false
    fullfile(r.source, 'structure.oebin'), 'structure.oebin', ~r.datOnly, false
    fullfile(r.source, 'sync_messages.txt'), 'sync_messages.txt', ~r.datOnly, false};
for f = {'text', 'timestamps', 'sample_numbers'}     % text messages (MessageCenter)
    files(end+1, :) = {fullfile(r.source, 'events', 'MessageCenter', [f{1} '.npy']), [f{1} '_messages.npy'], false, false}; %#ok<AGROW>
end

% settings: settings.xml for experiment1, settings_N.xml for experimentN
settingsFile = fullfile(r.node, 'settings.xml');
if r.experiment > 1, settingsFile = fullfile(r.node, sprintf('settings_%d.xml', r.experiment)); end
files(end+1, :) = {settingsFile, 'settings.xml', false, true};

% TTL events of the main stream
ttl = dir(fullfile(r.source, 'events', '*', 'TTL*'));
ttl = ttl([ttl.isdir]);
if numel(ttl) > 1
    warning('importRecordings:ttl', '%d TTL folders in %s; only %s is imported.', numel(ttl), r.source, fullfile(ttl(1).folder, ttl(1).name));
end
if ~isempty(ttl)
    ttlFolder = fullfile(ttl(1).folder, ttl(1).name);
    for f = {'states', 'timestamps', 'full_words', 'sample_numbers'}
        files(end+1, :) = {fullfile(ttlFolder, [f{1} '.npy']), [f{1} '_TTL.npy'], false, false}; %#ok<AGROW>
    end
end

% extra files saved next to the continuous data (keep their names, except doric)
extras = {'*timestamps.csv', '*tracking.avi', '*crop.avi', '*.doric', '*uLED_ttl*.csv', '*uLED_ttl*.txt'};
for e = extras
    d = dir(fullfile(streamFolder, e{1}));
    for kk = 1:numel(d)
        name = d(kk).name;
        if strcmp(e{1}, '*.doric') && numel(d) == 1, name = 'fiber.doric'; end
        files(end+1, :) = {fullfile(d(kk).folder, d(kk).name), name, false, false}; %#ok<AGROW>
    end
end

for kk = 1:size(files, 1)
    src = files{kk, 1}; dst = fullfile(dest, files{kk, 2});
    if ~isfile(src)
        if files{kk, 3}, error('Missing %s', src); end
        continue
    end
    if doMove && ~files{kk, 4}
        ok = movefile(src, dst, 'f');
    else
        ok = copyfile(src, dst, 'f');
    end
    if ~ok, error('Could not transfer %s', src); end
    fprintf('   %s\n', files{kk, 2});
end

fid = fopen(fullfile(dest, '.import_complete'), 'w');
fprintf(fid, 'source: %s\nimported: %s\n', r.source, char(datetime('now')));
if r.datOnly, fprintf(fid, 'start time: from folder name (no structure.oebin/sync_messages.txt)\n'); end
fclose(fid);
end

function ok = makeGlobalXml(r, outputFolder)
% global.xml for the subject folder: any xml at the top of the input folder or
% of the Open Ephys folder, otherwise the continuous.xml of the stream
ok = false;
top = fileparts(fileparts(r.node));       % folder that contains yyyy-mm-dd_hh-mm-ss
candidates = [dir(fullfile(top, '*.xml')); dir(fullfile(fileparts(r.node), '*.xml')); ...
    dir(fullfile(r.source, 'continuous', '*', 'continuous.xml'))];
if isempty(candidates), return; end
copyfile(fullfile(candidates(1).folder, candidates(1).name), fullfile(outputFolder, 'global.xml'));
fprintf('   global.xml <- %s\n', candidates(1).name);
ok = true;
end
