/*
 * TODO:
 * Properly resume the download after streams close (.part, .part.meta files)
 */
public sealed class Soup.FileDownloader : SingleDownloader, Downloader {
    public string url { get; construct; }
    public string? destination_filename { get; private set; }
    public Session session { get; construct; }
    private InputStream? download_stream = null;
    private FileOutputStream? file_stream = null;
    private File? destination_file;
    private string? last_server_etag = null;

    public FileDownloader (File dest_dir, string url, string? dest_filename = null, Session session = new Session (), Cancellable cancellable = new Cancellable ()) {
        Object (
            destination_directory: dest_dir,
            url: url,
            destination_filename: dest_filename,
            session: session,
            cancellable: cancellable
        );

        determine_content_length.begin ();
    }

    private async void determine_content_length () {
        var msg = new Soup.Message ("HEAD", url);
        try { yield session.send_async (msg, Priority.DEFAULT, cancellable); }
        catch (Error e) { warning ("Cannot get content length for %s: %s", url, e.message); }

        var headers = msg.response_headers;
        if (headers.get_encoding () == Soup.Encoding.CONTENT_LENGTH)
            content_length = (size_t) headers.get_content_length ();
    }

    public async File download (bool override_if_downloaded = true) throws Error {
        if (status == DownloadStatus.WORKING)
            throw new IOError.BUSY ("Already downloading");
        else if (status == DownloadStatus.FINISHED)
            return destination_file;
        else if (cancellable.is_cancelled ())
            throw new IOError.CANCELLED ("Cancelled");

        try {
            if (file_stream != null && download_stream != null && !file_stream.is_closed () && !file_stream.is_closing () && !download_stream.is_closed ())
                yield copy_data (cancellable);
            else if (yield init_download (override_if_downloaded)) {
                status = DownloadStatus.WORKING;
                yield copy_data (cancellable);
            }
        } catch (Error e) {
            status = DownloadStatus.NOT_STARTED;
            throw (owned) e;
        } finally {
            yield close_streams ();
        }

        if (status != DownloadStatus.PAUSED) {
            status = DownloadStatus.FINISHED;
            return destination_file;
        }
        else
            throw new DownloadError.PAUSED ("Download paused");
    }

    private async bool init_download (bool override_if_downloaded = true) throws Error {
        var msg = new Soup.Message ("GET", url);
        var req_headers = msg.request_headers;
        var resp_headers = msg.response_headers;

        if (total_downloaded > 0)
            req_headers.set_range ((int64) total_downloaded, -1);
        if (last_server_etag != null)
            req_headers.append ("If-Range", last_server_etag);

        download_stream = yield session.send_async (msg, Priority.DEFAULT, cancellable);

        if (destination_filename == null && !determine_filename (msg))
            throw new DownloadError.NO_FILENAME ("The file name is not specified and cannot be determined");

        destination_file = destination_directory.get_child (destination_filename);

        if (total_downloaded == 0)
            yield query_exists_size (cancellable);

        if (content_length == 0 && resp_headers.get_encoding () == Soup.Encoding.CONTENT_LENGTH)
            content_length = (size_t) resp_headers.get_content_length ();

        if (!override_if_downloaded && status != DownloadStatus.PAUSED && (ssize_t) content_length - total_downloaded <= 0)
            return false;

        unowned string? etag = resp_headers.get_one ("etag");
        if (etag != null && !etag.has_prefix ("w/"))
            last_server_etag = etag;

        if (msg.status_code == 206)
            file_stream = yield destination_file.append_to_async (FileCreateFlags.NONE, Priority.DEFAULT, cancellable);
        else if (msg.status_code == 200) {
            file_stream = yield destination_file.replace_async (null, false, FileCreateFlags.NONE, Priority.DEFAULT, cancellable);
            total_downloaded = 0;
        }
        else
            throw new DownloadError.HTTP_NOT_SUCCES_CODE ("Server returned status code %u", msg.status_code);

        return true;
    }

    private bool determine_filename (Soup.Message message) {
        HashTable<string, string> disposition_params;
        string? dest_name = null;

        if (message.response_headers.get_content_disposition (null, out disposition_params))
            dest_name = disposition_params["filename*"] ?? disposition_params["filename"];

        if (dest_name == null && (dest_name = Path.get_basename (message.uri.get_path ())) == ".")
            return false;

        destination_filename = dest_name;
        return true;
    }

    private async void query_exists_size (Cancellable? cancellable) throws Error {
        if (!destination_file.query_exists (cancellable))
            return;

        var file_info = yield destination_file.query_info_async (
            FileAttribute.STANDARD_SIZE,
            FileQueryInfoFlags.NOFOLLOW_SYMLINKS,
            Priority.DEFAULT,
            cancellable
        );

        total_downloaded = (size_t) file_info.get_size ();
    }

    private async void copy_data (Cancellable? cancellable) throws Error {
        uint8[] buf = new uint8[16384];
        ssize_t readed = 0;
        while (status == DownloadStatus.WORKING && (readed = yield download_stream.read_async (buf, Priority.DEFAULT, cancellable)) > 0) {
            size_t written;
            yield file_stream.write_all_async (buf[0:readed], Priority.DEFAULT, cancellable, out written);

            total_downloaded += written;
        }

        if (status == DownloadStatus.PAUSED)
            return;
    }

    private async bool close_streams () {
        bool no_error = true;

        if (download_stream != null) {
            if (!download_stream.is_closed ()) {
                try { yield download_stream.close_async (Priority.DEFAULT); }
                catch (Error e) {
                    critical ("Failed to close download stream: %s", e.message);
                    no_error = false;
                }
            }

            download_stream = null;
        }

        if (file_stream != null) {
            if (!file_stream.is_closed ()) {
                try { yield file_stream.close_async (Priority.DEFAULT); }
                catch (Error e) {
                    critical ("Failed to close file stream: %s", e.message);
                    no_error = false;
                }
            }

            file_stream = null;
        }

        return no_error;
    }
}
