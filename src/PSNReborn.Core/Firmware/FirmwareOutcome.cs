namespace PSNReborn.Core.Firmware;

/// <summary>File presence, fresh-process recognition and clean exit are distinct evidence.</summary>
public sealed record FirmwareOutcome(FirmwareState Files, int InstallExitCode, bool RecognizedAfterRestart, int? RestartExitCode)
{
    public bool Successful => Files.FilesPresent && InstallExitCode == 0 && RecognizedAfterRestart && RestartExitCode == 0;

    public string Description
    {
        get
        {
            var state = Files.FilesPresent ? $"Firmware {Files.Version} files are present." : "Required firmware files are missing or invalid.";
            var install = InstallExitCode == 0 ? "Installer exited successfully." : $"RPCS3 installer failed with exit code {InstallExitCode} (0x{unchecked((uint)InstallExitCode):X8}).";
            var restart = RestartExitCode is null ? "Fresh RPCS3 recognition has not been verified." :
                $"Fresh RPCS3 recognition: {(RecognizedAfterRestart ? "recognized" : "not recognized")}; exit code {RestartExitCode}.";
            return $"{state} {install} {restart}";
        }
    }
}
