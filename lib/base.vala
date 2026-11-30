namespace Soup {
    public errordomain DownloadError {
        NO_FILENAME,
        HTTP_NOT_SUCCES_CODE,
        PAUSED,
        OVERRIDE_NOT_ALLOWED
    }

    public enum DownloadStatus {
        NOT_STARTED,
        WORKING,
        FINISHED,
        PAUSED
    }

    public abstract class Downloader : Object {
        public size_t content_length { get; protected set; default = 0; } // in bytes
        public size_t total_downloaded { get; protected set; default = 0; } // in bytes
        public File destination_directory { get; construct; }
        public DownloadStatus status { get; protected set; default = DownloadStatus.NOT_STARTED; }
        public Cancellable cancellable { get; construct; }

        public virtual bool pause () {
            if (status == DownloadStatus.WORKING) {
                status = DownloadStatus.PAUSED;
                return true;
            }
            else
                return false;
        }
    }

    public interface SingleDownloader : Downloader {
        public abstract async File download (bool override_if_downloaded = true) throws Error;
    }

    public abstract class MultiDownloader : Downloader {
        public Gee.ArrayList<File> downloaded_files { get; default = new Gee.ArrayList<File> (); }
        public string base_url { get; construct; }

        public abstract async File[] download (bool override_if_downloaded = true) throws Error;
    }
}
