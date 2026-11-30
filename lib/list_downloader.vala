public sealed class Soup.ListDownloader : MultiDownloader {
    public Session session { get; construct; }
    private Gee.ArrayQueue<FileDownloader> downloaders = new Gee.ArrayQueue<FileDownloader> ();
    private FileDownloader? current_downloader = null;
    private Gee.HashMap<FileDownloader, size_t?> content_lengths = new Gee.HashMap<FileDownloader, size_t?> ();

    public ListDownloader (File dest_dir, string base_url, string[] paths, Session session = new Session (), Cancellable cancellable = new Cancellable ()) {
        Object (
            destination_directory: dest_dir,
            base_url: base_url,
            session: session,
            cancellable: cancellable
        );

        foreach (string path in paths)
            offer (path);
    }

    private static string? slice_start_slash (string str) {
        string? new_str = null;
        for (uint i = 0; i < str.length; i++) {
            if (str[i] != '/') {
                new_str = str[i:];
                break;
            }
        }

        if (new_str != null && new_str.length > 0)
            return new_str;
        else
            return null;
    }

    private void offer (string path) {
        string? clear_path = null;
        if (path.has_prefix ("/")) {
            clear_path = slice_start_slash (path);
            if (clear_path == null) {
                warning ("Wrong path: %s", path);
                return;
            }
        }

        var downloader = new FileDownloader (
            // File.new_build_filename (destination_directory.get_path (), path).get_parent (),
            destination_directory.resolve_relative_path (clear_path ?? path).get_parent (),
            base_url + path,
            null,
            session
        );

        downloader.notify["content-length"].connect ((pspec, obj) => {
            var dner = (FileDownloader) obj;

            size_t? current_length = content_lengths[dner];
            if (current_length != null)
                content_length -= current_length;

            content_length += dner.content_length;
            content_lengths[dner] = dner.content_length;
        });

        downloaders.offer (downloader);
    }

    public override async File[] download (bool override_if_downloaded = true) throws Error {
        if (status == DownloadStatus.WORKING)
            throw new IOError.BUSY ("Already WORKING");
        else if (status == DownloadStatus.FINISHED)
            return downloaded_files.to_array ();
        else if (cancellable.is_cancelled ())
            throw new IOError.CANCELLED ("Cancelled");

        status = DownloadStatus.WORKING;

        while (status != DownloadStatus.PAUSED && (current_downloader = downloaders.peek ()) != null) {
            size_t prev_total_downloaded = current_downloader.total_downloaded;
            ulong total_dn_signal = current_downloader.notify["total-downloaded"].connect (() => {
                total_downloaded += current_downloader.total_downloaded - prev_total_downloaded;
                prev_total_downloaded = current_downloader.total_downloaded;
            });

            try {
                downloaded_files.add (yield current_downloader.download (override_if_downloaded));

                downloaders.poll ();
                content_lengths.unset (current_downloader);
            } catch (DownloadError.PAUSED e) {
                status = DownloadStatus.PAUSED;
                throw (owned) e;
            } catch (Error e) {
                status = DownloadStatus.NOT_STARTED;
                throw (owned) e;
            } finally {
                current_downloader.disconnect (total_dn_signal);
            }
        }

        status = DownloadStatus.FINISHED;
        return downloaded_files.to_array ();
    }

    public override bool pause () {
        if (current_downloader == null || status != DownloadStatus.WORKING)
            return false;

        return current_downloader.pause ();
    }
}
