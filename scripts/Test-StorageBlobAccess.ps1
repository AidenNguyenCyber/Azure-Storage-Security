#Requires -Version 5.1

<#
.SYNOPSIS
Reads the small lab blob once and returns a result without printing its SAS URL.
.EXAMPLE
.\Test-StorageBlobAccess.ps1 -ClientLabel VM1 -Stage SubnetOnly
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)]
    [ValidateNotNullOrEmpty()]
    [string]$ClientLabel,

    [Parameter(Mandatory = $true)]
    [ValidateSet('Baseline', 'SubnetOnly', 'ClientException')]
    [string]$Stage,

    [string]$ExpectedText = 'Azure Storage lab baseline',

    [ValidateRange(1, 120)]
    [int]$TimeoutSeconds = 20
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName System.Net.Http

$secret = Read-Host 'Paste the complete HTTPS Blob SAS URL (input hidden)' -AsSecureString
$buffer = [IntPtr]::Zero
$client = $null
$response = $null
$plainUrl = $null
$uri = $null

try {
    $buffer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secret)
    $plainUrl = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($buffer)

    if (-not [Uri]::TryCreate($plainUrl, [UriKind]::Absolute, [ref]$uri)) {
        throw 'Enter the complete Blob SAS URL, not only the token.'
    }
    if ($uri.Scheme -ne 'https' -or
        -not $uri.Host.EndsWith('.blob.core.windows.net', [StringComparison]::OrdinalIgnoreCase) -or
        $uri.Query -notmatch '(^\?|&)sig=' -or
        -not [string]::IsNullOrEmpty($uri.UserInfo)) {
        throw 'Use an HTTPS Azure public-cloud Blob SAS URL with a signature.'
    }

    $handler = [System.Net.Http.HttpClientHandler]::new()
    $handler.AllowAutoRedirect = $false
    $client = [System.Net.Http.HttpClient]::new($handler)
    $client.Timeout = [TimeSpan]::FromSeconds($TimeoutSeconds)
    $null = $client.DefaultRequestHeaders.TryAddWithoutValidation('Cache-Control', 'no-cache')
    $null = $client.DefaultRequestHeaders.TryAddWithoutValidation('Pragma', 'no-cache')

    try {
        $response = $client.GetAsync($uri).GetAwaiter().GetResult()
        $body = $response.Content.ReadAsStringAsync().GetAwaiter().GetResult()
        $storageError = $response.Headers |
            Where-Object { $_.Key -eq 'x-ms-error-code' } |
            ForEach-Object { $_.Value -join ', ' }

        [pscustomobject]@{
            TimeUtc = [DateTime]::UtcNow.ToString('o')
            ComputerName = [Environment]::MachineName
            ClientLabel = $ClientLabel
            Stage = $Stage
            HttpStatus = [int]$response.StatusCode
            StorageErrorCode = $storageError
            ReadSucceeded = $response.IsSuccessStatusCode
            ContentMatchesExpected = $response.IsSuccessStatusCode -and
                ($body.Trim().TrimStart([char]0xFEFF).Trim() -eq $ExpectedText)
            Note = 'HTTP response received; compare this result with the expected stage.'
        }
    }
    catch {
        [pscustomobject]@{
            TimeUtc = [DateTime]::UtcNow.ToString('o')
            ComputerName = [Environment]::MachineName
            ClientLabel = $ClientLabel
            Stage = $Stage
            HttpStatus = $null
            StorageErrorCode = $null
            ReadSucceeded = $false
            ContentMatchesExpected = $false
            Note = 'No completed HTTP response. Check DNS, outbound HTTPS, TLS and connectivity.'
        }
    }
}
finally {
    if ($null -ne $response) { $response.Dispose() }
    if ($null -ne $client) { $client.Dispose() }
    if ($buffer -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($buffer)
    }
    $secret.Dispose()
    $plainUrl = $null
    $uri = $null
}
