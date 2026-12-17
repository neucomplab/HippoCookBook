function deleted = delete_amplifier_files(rootDir, varargin)
% Delete amplifier*.dat files of recording subfolders that are already
% concatenated into the session .dat.
%
% A subfolder .dat is deleted only if:
%   - the session has a *.MergePoints.events.mat that lists that subfolder, and
%   - the concatenated session .dat (sessionName.dat) exists and is not empty.
% amplifier*.dat files in any other folder are listed but never deleted.
%
% With 'removeOriginalDat', true, it also deletes sessionName_original.dat
% (the copy saved by medianSubtraction before the median is subtracted), only
% if sessionName.dat exists in the same folder and is not empty.
% Note: preprocessSession and processSession check if _original.dat exists.
%
% USAGE
%   delete_amplifier_files(rootDir)                    % asks for confirmation
%   delete_amplifier_files(rootDir, 'confirm', false)  % no question (batch)
%   delete_amplifier_files(rootDir, 'removeOriginalDat', true)
%
% INPUT
%   rootDir     Session folder, subject folder or any folder above them.
%
% <OPTIONAL>
%   confirm             Ask before deleting (y/n). Default true.
%   removeOriginalDat   Also delete sessionName_original.dat. Default false.
%   excludeFolders      Cell with folder names: nothing inside a folder with
%                       one of these names is touched (anywhere in the path,
%                       also above rootDir). Default {'unindexedSubjects',
%                       'unindexSession'}. Use {} to disable.
%   maxDepth            Deepest level of session folders below rootDir
%                       (0: rootDir is a session; 1: rootDir is a subject
%                       folder; 2: e.g. Y:\ with Y:\subject\session). Only
%                       these levels are searched (amplifier*.dat one level
%                       deeper), so Kilosort/phy folders are not scanned.
%                       Default 3.
%
% OUTPUT
%   deleted     Cell with the full paths of the deleted files.
%
% NCL 2026

p = inputParser;
addParameter(p, 'confirm', true, @islogical);
addParameter(p, 'removeOriginalDat', false, @islogical);
addParameter(p, 'excludeFolders', {'unindexedSubjects', 'unindexSession'}, @iscellstr);
addParameter(p, 'maxDepth', 3, @(x) isnumeric(x) && isscalar(x) && x >= 0);
parse(p, varargin{:});

deleted = {};
toDelete = {};

% paths with a folder named as any of excludeFolders are never touched
excl = p.Results.excludeFolders;
isExcl = @(f) any(ismember(regexp(f, '[\\/]', 'split'), excl));
nExcl = 0;

% search only the levels where sessions (and their recording subfolders) can be
maxDepth = p.Results.maxDepth;
fprintf('Searching %s (sessions up to %d level(s) below)...\n', rootDir, maxDepth);
[merge, nEx] = findAtLevels(rootDir, '*.MergePoints.events.mat', 0:maxDepth, isExcl); nExcl = nExcl + nEx;
fprintf('   %d session(s) with MergePoints\n', numel(merge));
[allDat, nEx] = findAtLevels(rootDir, 'amplifier*.dat', 1:maxDepth+1, isExcl); nExcl = nExcl + nEx;
fprintf('   %d amplifier*.dat\n', numel(allDat));

% 1. amplifier*.dat of subfolders covered by a concatenated session
if isempty(allDat)
    fprintf('No amplifier*.dat files found in %s\n', rootDir);
else
    allDatPath = arrayfun(@(f) fullfile(f.folder, f.name), allDat, 'UniformOutput', false);
    for kk = 1:numel(merge)
        basepath = merge(kk).folder;
        sessionName = erase(merge(kk).name, '.MergePoints.events.mat');
        sessionDat = dir(fullfile(basepath, [sessionName '.dat']));
        if isempty(sessionDat) || sessionDat.bytes == 0
            fprintf('Skipping %s: no concatenated %s.dat\n', basepath, sessionName);
            continue
        end
        S = load(fullfile(basepath, merge(kk).name), 'MergePoints');
        for ff = 1:numel(S.MergePoints.foldernames)
            sub = S.MergePoints.foldernames{ff};
            if ~isfolder(sub), sub = fullfile(basepath, sub); end    % names are usually relative
            d = dir(fullfile(sub, 'amplifier*.dat'));
            toDelete = [toDelete; arrayfun(@(f) fullfile(f.folder, f.name), d, 'UniformOutput', false)]; %#ok<AGROW>
        end
    end
    toDelete = unique(toDelete);
    toDelete(cellfun(isExcl, toDelete)) = [];
    kept = setdiff(allDatPath, toDelete);
    if ~isempty(kept)
        fprintf('Not deleted (folder not in any concatenated session):\n');
        fprintf('   %s\n', kept{:});
    end
end

% 2. sessionName_original.dat, if sessionName.dat exists
if p.Results.removeOriginalDat
    [orig, nEx] = findAtLevels(rootDir, '*_original.dat', 0:maxDepth, isExcl); nExcl = nExcl + nEx;
    fprintf('   %d *_original.dat\n', numel(orig));
    keptOrig = {};
    for kk = 1:numel(orig)
        sessionName = erase(orig(kk).name, '_original.dat');
        sessionDat = dir(fullfile(orig(kk).folder, [sessionName '.dat']));
        origPath = fullfile(orig(kk).folder, orig(kk).name);
        if isempty(sessionDat) || sessionDat.bytes == 0
            keptOrig{end+1, 1} = origPath; %#ok<AGROW>
        else
            toDelete{end+1, 1} = origPath; %#ok<AGROW>
        end
    end
    if isempty(orig)
        fprintf('No *_original.dat files found in %s\n', rootDir);
    end
    if ~isempty(keptOrig)
        fprintf('Not deleted (no %s.dat next to it):\n', 'sessionName');
        fprintf('   %s\n', keptOrig{:});
    end
end

if nExcl > 0
    fprintf('Ignored %d file(s) inside excluded folders (%s).\n', nExcl, strjoin(excl, ', '));
end

if isempty(toDelete)
    fprintf('Nothing to delete.\n');
    return
end

bytes = sum(cellfun(@(f) getfield(dir(f), 'bytes'), toDelete)); %#ok<GFLD>
fprintf('Files to delete (already in the session .dat), %.1f GB:\n', bytes/1e9);
fprintf('   %s\n', toDelete{:});

if p.Results.confirm
    warning('This action will delete these files permanently!');
    resp = input('\nDo you want to delete these files? (y/n): ', 's');
    if ~strcmpi(resp, 'y')
        fprintf('No files were deleted.\n');
        return
    end
end
for kk = 1:numel(toDelete)
    delete(toDelete{kk});
    fprintf('Deleted: %s\n', toDelete{kk});
end
deleted = toDelete;
fprintf('%d file(s) deleted, %.1f GB freed.\n', numel(deleted), bytes/1e9);
end

%% ------------------------------------------------------------------------
function [d, nExcl] = findAtLevels(rootDir, pattern, levels, isExcl)
% files matching pattern exactly 'levels' folders below rootDir (no full recursion)
d = dir(fullfile(rootDir, pattern)); d = d([]);
for lv = levels
    stars = repmat({'*'}, 1, lv);
    d = [d; dir(fullfile(rootDir, stars{:}, pattern))]; %#ok<AGROW>
end
d = d(~[d.isdir]);
ex = arrayfun(@(f) isExcl(f.folder), d);
nExcl = sum(ex); d(ex) = [];
end
