%% Tutorial for session processing

% 1% First, import the Open Ephys recordings from the recording computer or SSD
%   to the subject folder in the analysis unit (computer, NAS...). Recordings
%   are organized in session folders (one per recording day) by
%   'importRecordings(inputFolder(s), subjectFolder)'. Use 'dryRun', true to
%   see the plan first. With inputFolder = subjectFolder, raw Open Ephys
%   folders already copied there are reorganized in place (files are moved).
%   Original folders are never deleted: remove them manually after checking.
%   Example:

importRecordings('E:\fCck1', 'Z:\unindexedSubjects\fCck1', 'dryRun', true);
importRecordings('E:\fCck1', 'Z:\unindexedSubjects\fCck1');

% 2% Then, preprocess session (includes artifacts removal, median signal
%   removal, LFP and Kilosort, and running computeSessionSummary by 'batch_preprocessSession('basepath','sessionBasepath').
%   Example:
batch_preprocessSession('basepath','C:\wt3','analysisPath','F:\fCr1','cleanArtifacts',({[],1}),'analogChannelsList',[],'digitalChannelsList',1);

preprocessSession('basepath','C:\wt3\wt3_241118_sess8','analysisPath','F:\fCr1','cleanArtifacts',({[],1}),'analogChannelsList',[],'digitalChannelsList',1);

% Spike sorting

% <OPTIONAL> If summary was not processed, it can be run in batch by 'batch_preprocessSession'
batch_sessionSummary('basepath','G:\data\fPv4','cleanArtifacts',({65,[]}),'analogChannelsList',65,'digitalChannelsList',0);

% 3% CLEAN SESSIONS MANUALLY BY PHY

% 4% Processs individual sessions by by 'processSession'. Example:

processSession('digital_optogenetic_channels',[],'analog_optogenetic_channels',7,'promt_hippo_layers',true,'manual_analog_pulses_threshold',true);


% 5% Index session
indexNewSession;

% 6% Once a database has been created, use loadProjectResults to stack results for all sessions
% an enjoy data analysis!
[projectResults, projectSessionResults] = ...
        loadProjectResults('project', 'InterneuronsLibrary',...
        'analysis_project_path', 'C:\Users\valeg\Dropbox\ProjectsOnLine\interneuronsLibrary\data','loadLast',false);
    