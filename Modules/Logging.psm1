
$moduleName = "Logging"

#Region Functions

function Write-Message ()
{
	# This function write the message to the console window and also to the log file

	Param(
		[parameter(Mandatory=$true)]
        [ValidateSet("Activity", "Info", "OK", "Warning", "Error", "Heading", "Heading2", "ProcessActivityStart", "ProcessActivity", "ProcessActivityEnd", "Prompt")]
        [string]$MessageType,

		[parameter(Mandatory=$true)] 
        [string]$Message,
		
        [bool]$ReturnAsString,
		
        [string]$Parameter,
		
        [string]$ExceptionMessage
	)

	# Add carriage return ("`r") to the end of the text, otherwise notepad won't recognize the line end
	$preparedMessage = $null

	if ($messageType -eq "Activity")
	{
		$preparedMessage = (" {0} [Activity] {1}..." -f (Get-TimeStampForLog), $message.TrimEnd("."))
        Write-Host -ForegroundColor White ($preparedMessage + "`r")
	}
	elseif ($messageType -eq "Info")
	{
		$preparedMessage = (" {0} [Info] {1}." -f (Get-TimeStampForLog), $message.TrimEnd("."))
		Write-Host -ForegroundColor White ($preparedMessage + "`r")
	}
	elseif ($messageType -eq "Error")
	{
		$preparedMessage = (" {0} [Error] {1}.{2}" -f (Get-TimeStampForLog), $message.TrimEnd("."), "`r")

		if ($exceptionMessage)
		{
			$preparedMessage += (" {0} [Error] {1}." -f (Get-TimeStampForLog), $exceptionMessage.TrimEnd("."))
		}

		Write-Host -ForegroundColor Red ($preparedMessage + "`r")
	}
	elseif ($messageType -eq "Warning")
	{
		$preparedMessage = (" {0} [Warning] {1}." -f (Get-TimeStampForLog), $message.TrimEnd("."))
		Write-Host -ForegroundColor Yellow ($preparedMessage + "`r")
	}
	elseif ($messageType -eq "OK")
	{
		$preparedMessage = (" {0} [OK] {1}." -f (Get-TimeStampForLog), $message.TrimEnd("."))
		Write-Host -ForegroundColor Green ($preparedMessage + "`r")
	}
	elseif ($messageType -eq "Heading")
	{
		$preparedMessage = " " + $message
		
		Write-Host "`r"
		Write-Host "`r"
		Write-Host -ForegroundColor White ($preparedMessage + "`r")
		
		$width = Get-ConsoleWidth
		$lineWidth = $width - 2
		
		for ($i = 0; $i -lt 2; $i++)
		{
            $underline = " "

			for ($j = 0; $j -lt $lineWidth; $j++)
			{
				$underline = $underline + "-"
			}

            Write-Host -ForegroundColor White ($underline + "`r")
		}
	}
    elseif ($messageType -eq "Heading2")
	{
		$preparedMessage = " " + $message
		
		Write-Host "`r"
		Write-Host "`r"
		Write-Host -ForegroundColor White ($preparedMessage + "`r")
		
		$width = Get-ConsoleWidth
		$underline = " "
		for ($i = 0; $i -lt $width - 2; $i++)
		{
			$underline = $underline + "-"
		}
		Write-Host -ForegroundColor White ($underline + "`r")
	}
	elseif ($messageType -eq "ProcessActivityStart")
	{
        $preparedMessage = (" {0} -> {1}..." -f (Get-TimeStampForLog), $message.TrimEnd("."))
		Write-Host -ForegroundColor White -NoNewline $preparedMessage 
	}
	elseif ($messageType -eq "ProcessActivity")
	{
		Write-Host -ForegroundColor White -NoNewline $message 
	}
	elseif ($messageType -eq "ProcessActivityEnd")
	{
		Write-Host -ForegroundColor White "`r"
	}
	elseif ($messageType -eq "Prompt")
	{
		$preparedMessage = (" {0} [Prompt] {1}" -f (Get-TimeStampForLog), $message.TrimEnd(".").TrimEnd(":"))

		if ($ReturnAsString -eq $true)
		{
			$preparedMessage
		}
		else
		{
			Write-Host -ForegroundColor Yellow ($preparedMessage) -NoNewline
		}
	}
}

function Get-ConsoleWidth
{
	# This function returns the width of the current console window
	$returnValue = $null
	
	if ($Host -and $Host.UI -and $Host.UI.RawUI)
	{
		$rawUI = $Host.UI.RawUI
		$returnValue = $rawUI.BufferSize.Width
	}
	
	$returnValue
}

function Initialize-Folder ($Path)
{
	# This function checks if the folder exists. If the folder does not exist, it creates it.
	$check = Test-Path -PathType Container $path

	if ($check -eq $false)
	{
		New-Item $path -type Directory | Out-Null
	} 
}

function Start-Logging ($ScriptName, $ScriptFolder)
{
	# Starts the Logger

    # Create path to log file folder
    $scriptLogFolder = Join-Path $scriptFolder "Log"

    # Create the log folder if it does not exist
    Initialize-Folder $scriptLogFolder

    # Start transcript if we are not running in ISE (because ISE does not support transcript)
    if ($host.name -eq 'ConsoleHost')
    {
        # Assemble transcript path
        $currentDateAndTime = Get-Date -format "yyyy-MM-d_HH_mm_ss"
        $transscriptPath = Join-Path $scriptLogFolder ("{0}_{1}.log" -f $scriptName, $currentDateAndTime)

        # Start Transcript
        Start-Transcript -Path $transscriptPath
    }

    $global:startTime = Get-Date
    Write-Message "Heading" ("{0} started at {1}" -f $scriptName, $startTime)
    
    Remove-FilesOlderThen $global:logFileRetentionDays $scriptLogFolder
}

function Stop-Logging ($ScriptName)
{
	# Stops the Logger.

    $endTime = Get-Date
    Write-Message "Heading" ("{0} finished at {1}" -f $scriptName, $endTime)

    $timeSpan = $endTime - $global:startTime
    Write-Message "Info" ("Duration was {0:00} hours {1:00} minutes and {2:00} seconds" -f $timeSpan.Hours, $timeSpan.Minutes, $timeSpan.Seconds)

    # Start transcript if we are not running in ISE (because ISE does not support transcript)
    if ($host.name -eq 'ConsoleHost')
    {
        Stop-Transcript
    }
}

function Remove-FilesOlderThen($LogFileRetetionDays, $DestinationFolder)
{
	# Removes all Log files older than a provided date / day.

    Write-Message "Info" ("Processing old log files")
    
    # Delete old log files
    $currentDateAndTime = Get-Date
    $deleteFilesOlderThen = $currentDateAndTime.AddDays(-$logFileRetentionDays)
    
    $filesToDelete = Get-Childitem $destinationFolder | Where-Object {$_.LastWriteTime -le $deleteFilesOlderThen}
    
    if ($null -ne $filesToDelete)
    {
        Write-Message "Info" ("Found some log files older then '{0}'" -f $deleteFilesOlderThen)
        
        foreach ($file in $filesToDelete) 
        {
            Write-Message "Activity" ("Deleting file '{0}'" -f $file)
            Remove-Item $file.FullName | out-null
        }
    }
    else
    {
        Write-Message "Info" ("No log files found older then '{0}'" -f $deleteFilesOlderThen)
    }
}

function Get-TimeStampForLog
{
    (Get-Date).ToString("[yyyy-MM-dd HH:mm:ss]")
}

#Endregion

# Export only some functions
Export-ModuleMember -function Write-Message, Start-Logging, Stop-Logging

if ($?)
{
	Write-Message -MessageType OK -Message ("PowerShell module '{0}' imported" -f $moduleName)
}
else
{
	Write-Message -MessageType Error -Message ("Error importing PowerShell module '{0}'" -f $moduleName)
}
