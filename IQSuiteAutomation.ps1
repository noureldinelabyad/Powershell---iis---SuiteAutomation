#########################################################################################
#########################################################################################
## 
##  
##  Skript für IQSuite IIS Automatione
##  Das Skript automatisiert die Kofiguration der IIS Parameter nach Instatllation 
##  von IQSuite auf dem Windows Server. 
##  
##  Das Skript muss als Admin ausgeführt werden. Vorraussetzung ist das Durchlaufen
##  der initialen Konfiguration der User Credentials.
##  
##  Version 1.0
##  -----------------------------------------------------------------------------------
##
##  
#########################################################################################
#########################################################################################



# Logging
function Get-ScriptDirectory {
    if ($psise) { Split-Path $psise.CurrentFile.FullPath }
    else { $PSScriptRoot }
}

# Get script path to load other files
$global:scriptFolder = Get-ScriptDirectory

# Set script name and log file retention date
$global:scriptName = "IQSuiteAutomation.ps1"
$global:logFileRetentionDays = "1000"

$global:appPoolName = "TestWebClientSite2"
$global:siteName = "TestWebClientSite2"
$global:physicalPath = (Get-Website -Name $siteName).physicalPath

try{
    # Import Modules
    Import-Module (Join-Path $global:scriptFolder "Modules\Logging.psm1") -Force
}
catch
{
    Exit -1
}


# Start Logging
Start-Logging -ScriptName $global:scriptName -ScriptFolder $global:scriptFolder


#TODO Nour - > Hier muss das Skript rein.

#Configure Authentication Settings on the site
function Set-AuthenticationSettings {
    Write-Message -MessageType Heading2 -Message "Configure Authentication Settings - $siteName"

    $authSettings = @(
        @{ 
            Description = "Enable Anonymous Authentication"
            Path = "system.webServer/security/authentication/anonymousAuthentication"
            Name = "enabled"
            Value = $true
        },
        @{ 
            Description = "Disable Windows Authentication"
            Path = "system.webServer/security/authentication/windowsAuthentication"
            Name = "enabled"
            Value = $false
        },
        @{ 
            Description = "Set useKernelMode to false"
            Path = "system.webServer/security/authentication/windowsAuthentication"
            Name = "useKernelMode"
            Value = $false
        },
        @{ 
            Description = "Set useAppPoolCredentials to false"
            Path = "system.webServer/security/authentication/windowsAuthentication"
            Name = "useAppPoolCredentials"
            Value = $false
        }
    )

    foreach ($setting in $authSettings) {
        try {
            Write-Message -MessageType Activity -Message "$($setting.Description)..."
            Set-WebConfigurationProperty -Filter $setting.Path `
                                         -PSPath "IIS:\Sites\$siteName" `
                                         -Name $setting.Name -Value $setting.Value

            Write-Message -MessageType OK -Message "$($setting.Description) succeeded."
        }
        catch {
            Write-Message -MessageType Error -Message "$($setting.Description) failed: $_"
        }
    }

    Write-Message -MessageType OK -Message "All authentication settings applied to $siteName."
}

function Add-UrlRewriteRule {
    Write-Message -MessageType Heading2 -Message "Adding URL Rewrite Rule - Remove www-Authenticate"

    $rewritePath = Join-Path $physicalPath "web.config"

    try {
        [xml]$config = Get-Content $rewritePath -Raw
    }
    catch {
        Write-Message -MessageType Error -Message "Failed to load web.config: $_"
        return
    }

    $root = $config.SelectSingleNode("/configuration")
    if (-not $root) {
        Write-Message -MessageType Error -Message "Missing <configuration> root node."
        return
    }

    $elements = @{}

    # Define the structure up front
    try {
        $elements["system.webServer"] = $root.SelectSingleNode("system.webServer")
        if (-not $elements["system.webServer"]) {
            $elements["system.webServer"] = $config.CreateElement("system.webServer")
            $root.AppendChild($elements["system.webServer"]) | Out-Null
            Write-Message -MessageType Info -Message "Created <system.webServer>"
        }

        $elements["rewrite"] = $elements["system.webServer"].SelectSingleNode("rewrite")
        if (-not $elements["rewrite"]) {
            $elements["rewrite"] = $config.CreateElement("rewrite")
            $elements["system.webServer"].AppendChild($elements["rewrite"]) | Out-Null
            Write-Message -MessageType Info -Message "Created <rewrite>"
        }

        $elements["outboundRules"] = $elements["rewrite"].SelectSingleNode("outboundRules")
        if (-not $elements["outboundRules"]) {
            $elements["outboundRules"] = $config.CreateElement("outboundRules")
            $elements["rewrite"].AppendChild($elements["outboundRules"]) | Out-Null
            Write-Message -MessageType Info -Message "Created <outboundRules>"
        }

        # Clean any existing rule
        foreach ($existingRule in $elements["outboundRules"].SelectNodes("rule")) {
            if ($existingRule.name -eq "Remove www-Authenticate") {
                $elements["outboundRules"].RemoveChild($existingRule) | Out-Null
                Write-Message -MessageType Info -Message "Removed existing rule 'Remove www-Authenticate'."
            }
        }

        # Build the rule parts
        $rule = $config.CreateElement("rule")
        $rule.SetAttribute("name", "Remove www-Authenticate")
        $rule.SetAttribute("enabled", "true")
        $rule.SetAttribute("patternSyntax", "ECMAScript")
        $rule.SetAttribute("stopProcessing", "true")

        $ruleParts = @{}

        $match = $config.CreateElement("match")
        $match.SetAttribute("serverVariable", "RESPONSE_WWW-Authenticate")
        $match.SetAttribute("pattern", ".+")
        $ruleParts["match"] = $match

        $conditions = $config.CreateElement("conditions")

        $cond1 = $config.CreateElement("add")
        $cond1.SetAttribute("input", "{HTTP_HOST}")
        $cond1.SetAttribute("pattern", ".+")
        $conditions.AppendChild($cond1) | Out-Null

        $cond2 = $config.CreateElement("add")
        $cond2.SetAttribute("input", "{URL}")
        $cond2.SetAttribute("pattern", "/api/gbs/auth.svc/authorizebyidentity")
        $conditions.AppendChild($cond2) | Out-Null

        $ruleParts["conditions"] = $conditions

        $action = $config.CreateElement("action")
        $action.SetAttribute("type", "Rewrite")
        $action.SetAttribute("value", "")
        $ruleParts["action"] = $action

        # Append all rule parts with error-checking
        foreach ($key in $ruleParts.Keys) {
            try {
                $rule.AppendChild($ruleParts[$key]) | Out-Null
                Write-Message -MessageType Info -Message "Added <$key> block to rule."
            }
            catch {
                Write-Message -MessageType Error -Message "Failed to add <$key> to rule: $_"
            }
        }

        # Add full rule to outboundRules
        try {
            $elements["outboundRules"].AppendChild($rule) | Out-Null
            Write-Message -MessageType OK -Message "URL Rewrite rule 'Remove www-Authenticate' created."
        }
        catch {
            Write-Message -MessageType Error -Message "Failed to attach rule to <outboundRules>: $_"
        }

        # Save to file
        try {
            $config.Save($rewritePath)
            Write-Message -MessageType OK -Message "Web.config saved successfully with rewrite rule."
        }
        catch {
            Write-Message -MessageType Error -Message "Failed saving web.config: $_"
        }

    }
    catch {
        Write-Message -MessageType Error -Message "Unexpected failure in rewrite logic: $_"
    }
}

function Update-WebConfigLogging {
    Write-Message -MessageType Heading2 -Message "Modifying Web.config Logging Settings on $siteName"

    try {
        $configPath = Join-Path $physicalPath "web.config"

        if (-Not (Test-Path $configPath)) {
            throw "Web.config not found at $configPath"
        }

        [xml]$config = Get-Content $configPath -Raw

        $root = $config.SelectSingleNode("/configuration")
        if (-not $root) {
            throw "Missing <configuration> root element."
        }

        # Create <appSettings> if missing
        $appSettings = $root.SelectSingleNode("appSettings")
        if (-not $appSettings) {
            $appSettings = $config.CreateElement("appSettings")
            $root.AppendChild($appSettings) | Out-Null
        }

        $settings = @{
            "Logging:File:Enable"               = "true"
            "Logging:File:Path"                 = ".\logs"
            "Logging:File:Level"                = "Verbose"
            "Logging:File:RollingInterval"      = "Hour"
            "Logging:File:RetainedFileCountLimit" = "336"
        }

        foreach ($key in $settings.Keys) {
            try {
                $existing = $appSettings.SelectSingleNode("add[@key='$key']")

                if ($existing) {
                    $existing.SetAttribute("value", $settings[$key])
                    Write-Message -MessageType Info -Message "Updated setting '$key' to '$($settings[$key])'."
                }
                else {
                    $newAdd = $config.CreateElement("add")
                    $newAdd.SetAttribute("key", $key)
                    $newAdd.SetAttribute("value", $settings[$key])
                    $appSettings.AppendChild($newAdd) | Out-Null
                    Write-Message -MessageType Info -Message "Added setting '$key' with value '$($settings[$key])'."
                }
            }
            catch {
                Write-Message -MessageType Error -Message "Failed to add or update key '$key': $_"
            }
        }

        $config.Save($configPath)

        Write-Message -MessageType OK -Message "Logging settings updated successfully in Web.config."
    }
    catch {
        Write-Message -MessageType Error -Message ("Failed to update logging settings: $_")
    }
}

function Set-AppPoolRecycling {
    Write-Message -MessageType Heading2 -Message "Configuring App Pool Recycling Settings for $appPoolName"

    try {
        # Set Idle Timeout to 0
        try {
            Set-ItemProperty "IIS:\AppPools\$appPoolName" -Name "processModel.idleTimeout" -Value ([TimeSpan]::FromMinutes(0))
            Write-Message -MessageType OK -Message "Idle Timeout set to 0 minutes."
        } catch {
            Write-Message -MessageType Error -Message "Failed to set Idle Timeout: $_"
        }

        # Set Regular Time Interval (PeriodicRestart.Time) to 0
        try {
            Set-ItemProperty "IIS:\AppPools\$appPoolName" -Name "recycling.periodicRestart.time" -Value ([TimeSpan]::FromMinutes(0))
            Write-Message -MessageType OK -Message "Periodic Restart Time set to 0 minutes."
        } catch {
            Write-Message -MessageType Error -Message "Failed to set Periodic Restart Time: $_"
        }

        # Set Specific Recycle Time to 05:00
        try {
        Write-Message -MessageType Activity -Message "Configuring specific recycle time to 05:00..."

        $recycleSchedulePath = "system.applicationHost/applicationPools/add[@name='$appPoolName']/recycling/periodicRestart/schedule"
        $psPath = "MACHINE/WEBROOT/APPHOST"
        $targetTime = "05:00:00"

        # Get current scheduled times
        $currentEntries = Get-WebConfigurationProperty -Filter $recycleSchedulePath -PSPath $psPath -Name "collection"

        $alreadyExists = $false

        foreach ($entry in $currentEntries) {
            if ($entry.value -eq $targetTime) {
                $alreadyExists = $true
                Write-Message -MessageType Info -Message "Recycle time $targetTime already exists. Removing old entry..."
                Remove-WebConfigurationProperty -Filter $recycleSchedulePath -PSPath $psPath -Name "." -AtElement @{value = $targetTime} -ErrorAction SilentlyContinue
                Write-Message -MessageType Info -Message "Old recycle time $targetTime removed."
            }
        }

        # Add the new entry (safe regardless if it existed or not)
        Write-Message -MessageType Info -Message "Adding recycle time $targetTime..."
        Add-WebConfigurationProperty -Filter $recycleSchedulePath -PSPath $psPath -Name "." -Value @{value = $targetTime}
        Write-Message -MessageType OK -Message "Specific recycle time set to $targetTime."

    } catch {
        Write-Message -MessageType Error -Message "Failed to set recycle schedule: $_"
    }


    } catch {
        Write-Message -MessageType Error -Message "App Pool Recycling configuration failed: $_"
    }
}

function Reset-iis {
   Write-Message -MessageType Heading2 -Message "Restarting IIS Service"

    try {
        #to capture the output and logs
        $result = iisreset /restart

        if ($LASTEXITCODE -eq 0) {
            Write-Message -MessageType Info -Message "iisreset output:`n$result"
            Write-Message -MessageType OK -Message "IIS restarted successfully."

        }
        else {
            Write-Message -MessageType Info -Message "iisreset output:`n$result"
            Write-Message -MessageType Error -Message "IIS restart failed. Exit code: $LASTEXITCODE"
        }
    }
    catch {
        Write-Message -MessageType Error -Message ("IIS restart threw an exception: $_")
    }

}

Set-AuthenticationSettings

Add-UrlRewriteRule

Set-AppPoolRecycling

Reset-iis

Stop-Logging -ScriptName $global:scriptName
Exit 0