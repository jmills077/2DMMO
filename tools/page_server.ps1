# A tiny web server for the browser build, used by play_in_browser.ps1.
# Serves the files in -Root at http://localhost:<Port>/ until it is stopped.
param([string]$Root, [int]$Port = 8060)
$Root = [IO.Path]::GetFullPath($Root)
$types = @{
	".html" = "text/html"; ".js" = "application/javascript"; ".wasm" = "application/wasm";
	".pck" = "application/octet-stream"; ".png" = "image/png"; ".ico" = "image/x-icon"; ".svg" = "image/svg+xml"
}
$listener = New-Object System.Net.HttpListener
$listener.Prefixes.Add("http://localhost:$Port/")
$listener.Start()
while ($listener.IsListening) {
	$context = $listener.GetContext()
	try {
		$name = [Uri]::UnescapeDataString($context.Request.Url.AbsolutePath.TrimStart("/"))
		if ($name -eq "") { $name = "index.html" }
		$file = [IO.Path]::GetFullPath((Join-Path $Root $name))
		if ($file.StartsWith($Root) -and (Test-Path $file -PathType Leaf)) {
			$type = $types[[IO.Path]::GetExtension($file).ToLower()]
			if (-not $type) { $type = "application/octet-stream" }
			$context.Response.ContentType = $type
			$context.Response.Headers.Add("Cache-Control", "no-cache")
			$bytes = [IO.File]::ReadAllBytes($file)
			$context.Response.ContentLength64 = $bytes.Length
			$context.Response.OutputStream.Write($bytes, 0, $bytes.Length)
		} else {
			$context.Response.StatusCode = 404
		}
	} catch {
	} finally {
		$context.Response.Close()
	}
}
