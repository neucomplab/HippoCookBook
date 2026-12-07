function deleted = delete_amplifier_files(rootDir, varargin)
% Delete amplifier*.dat files of recording subfolders that are already
% concatenated into the session .dat.
%
% A subfolder .dat is deleted only if:
%   - the session has a *.MergePoints.events.mat that lists that subfolder, and
%   - the concatenated session .dat (sessionName.dat) exists and is not empty.
% amplifier*.dat files in any other folder are listed but never deleted.
%
% USAGE
%   delete_amplifier_files(rootDir)                    % asks for confirmation
%   delete_amplifier_files(rootDir, 'confirm', false)  % no question (batch)
%
% INPUT
%   rootDir     Session folder, subject folder or any folder above them.
%
% <OPTIONAL>
%   confirm     Ask before deleting (y/n). Default true.
%
% OUTPUT
%   deleted     Cell with the full paths of the deleted files.
%
% NCL 2026

p = inputParser;
addParameter(p, 'confirm', true, @islogical);
parse(p, varargin{:});

deleted = {};
allDat = dir(fullfile(rootDir, '**', 'amplifier*.dat'));
if isempty(allDat)
    fprintf('No amplifier*.dat files found in %s\n', rootDir);
    return
end
allDatPath = arrayfun(@(f) fullfile(f.folder, f.name), allDat, 'UniformOutput', false);

% files covered by a concatenated session
toDelete = {};
merge = dir(fullfile(rootDir, '**', '*.MergePoints.events.mat'));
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

kept = setdiff(allDatPath, toDelete);
if ~isempty(kept)
    fprintf('Not deleted (folder not in any concatenated session):\n');
    fprintf('   %s\n', kept{:});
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
