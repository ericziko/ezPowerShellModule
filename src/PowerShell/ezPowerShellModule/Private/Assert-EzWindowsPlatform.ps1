function Assert-EzWindowsPlatform {
    <#
    .SYNOPSIS
        Throws a terminating PlatformNotSupportedException when not running on Windows.
    .DESCRIPTION
        Call this at the top of every Windows-only public function:

            Assert-EzWindowsPlatform -CommandName $MyInvocation.MyCommand.Name

        Windows-only functions are still exported on every platform, so they are
        discoverable everywhere and fail with one consistent, clear error.
    #>
    [CmdletBinding()]
    param(
        [Parameter(Mandatory)]
        [ValidateNotNullOrEmpty()]
        [string]$CommandName
    )

    $platform = Get-EzOSPlatform
    if ($platform -ne 'Windows') {
        $exception = [System.PlatformNotSupportedException]::new(
            "$CommandName is only supported on Windows. Current platform: $platform.")
        $errorRecord = [System.Management.Automation.ErrorRecord]::new(
            $exception,
            'EzWindowsOnly',
            [System.Management.Automation.ErrorCategory]::NotImplemented,
            $CommandName)
        $PSCmdlet.ThrowTerminatingError($errorRecord)
    }
}
