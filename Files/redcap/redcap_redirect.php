<?php
define('NOAUTH',true);
// Call redcap_connect
require_once("redcap_connect.php");

/* @var string $homepage_contact_email */
/* @var string $redcap_version */
/* @var string $redcap_base_url */
global $homepage_contact_email, $redcap_version,
       $redcap_base_url; // Enables the "Return to Home Page" button to work on installations served from "/redcap/" instead of the webroot "/".

$requestUri = filter_var($_SERVER['REQUEST_URI'], FILTER_SANITIZE_URL);

// Check the redirectURL for a redcap version - https://regex101.com/r/q7oCR5/1
$re = '/^(.*\/redcap_v)(\d+\.\d+\.\d+)(\/.*?)(\?.*)*$/';
preg_match($re, $requestUri, $uriMatches);
$uriVersion = empty($uriMatches[2]) ? NULL : $uriMatches[2];

// See if we have a version in the url and it is not current
if (!empty($uriVersion) && ($uriVersion !== $redcap_version)) {

    // Rebuild the new url with the current db version
    $newUrl = $uriMatches[1] . $redcap_version . $uriMatches[3];

    // Build the server path to the url
    $newUrlPath = $_SERVER['DOCUMENT_ROOT'] . $newUrl;

    // Check if path is valid
    if (file_exists($newUrlPath)) {
        // Let's build the redirect uri (which includes the query string)
        $newUri = $newUrl . $uriMatches[4];
        header("Location: $newUri");
        exit;
    }
}

// Generate a nice 404 Page
http_response_code(404);
$HtmlPage = new HtmlPage();
$HtmlPage->PrintHeaderExt();

// Get Server Request scheme ('http' vs 'https')
if ( (! empty($_SERVER['REQUEST_SCHEME']) && $_SERVER['REQUEST_SCHEME'] == 'https') ||
        (! empty($_SERVER['HTTPS']) && $_SERVER['HTTPS'] == 'on') ||
        (! empty($_SERVER['SERVER_PORT']) && $_SERVER['SERVER_PORT'] == '443') ) {
    $server_request_scheme = 'https';
} else {
    $server_request_scheme = 'http';
}

$fullUrl = $server_request_scheme . "://" . $_SERVER['HTTP_HOST'] . $requestUri;

$mailUrl = "mailto:$homepage_contact_email?subject=Invalid-404-Url&body=" .
        rawurlencode(htmlspecialchars_decode( "The following url was not found:\n\n" . $fullUrl . "\n\n"));

?>
    <div class="jumbotron">
        <table>
            <tbody>
            <tr>
                <td>
                    <img class="pr-4" src="<?php echo APP_PATH_IMAGES . "app_logo.png" ?>"/>
                </td>
                <td>
                    <h1 class="d-inline-block display-4">Page Not Found</h1>
                    <p class="d-inline-block lead">The requested URL was not found on this server:</p>
                    <code class="d-inline-block text-secondary"><?php echo $fullUrl ?></code>
                </td>
            </tr>
            </tbody>
        </table>
        <hr class="my-4">
        <p class="lead">
            <a class="btn btn-danger text-white btn-lg mr-2" href="<?php echo $redcap_base_url ?>" role="button">Return to Home Page</a>
            <a class="btn btn-danger text-white btn-lg" target="_BLANK" href="<?php echo $mailUrl ?>" role="button">Contact Us</a>
        </p>
    </div>
<?php
