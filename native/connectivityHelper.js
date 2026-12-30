window.jmpCheckServerConnectivity = (() => {
    let activeController = null;

    // automatic: the chooser asks again by itself, see SystemComponent::checkServerConnectivity.
    const checkFunc = async function(url, automatic = false) {
        // Abort any in-progress check
        if (activeController) {
            activeController.abort();
        }

        // Wait for API
        let attempts = 0;
        while (!window.api && attempts < 50) {
            await new Promise(resolve => setTimeout(resolve, 100));
            attempts++;
        }
        if (!window.api) {
            throw new Error('WebChannel not available');
        }

        // Create abort controller for this check
        const controller = new AbortController();
        activeController = controller;

        return new Promise((resolve, reject) => {
            // Handle abort
            controller.signal.addEventListener('abort', () => {
                if (handler) {
                    window.api.system.serverConnectivityResult.disconnect(handler);
                }
                reject(new Error('Connection cancelled'));
            });

            // trouble: why asking again later may help. The phone only says whether nobody answered; the iPad says nothing.
            let handler = (resultUrl, success, resolvedUrl, errorMessage, trouble) => {
                if (resultUrl === url && !controller.signal.aborted) {
                    window.api.system.serverConnectivityResult.disconnect(handler);
                    handler = null;
                    if (activeController === controller) {
                        activeController = null;
                    }
                    if (success) {
                        resolve(resolvedUrl);
                    } else {
                        reject(Object.assign(new Error(errorMessage || '无法连接服务器'), {trouble: trouble === true ? 'no-answer' : trouble || ''}));
                    }
                }
            };

            window.api.system.serverConnectivityResult.connect(handler);
            window.api.system.checkServerConnectivity(url, ...(automatic ? [true] : []));
        });
    };

    // Expose abort function for cancellation
    checkFunc.abort = () => {
        if (activeController) {
            activeController.abort();
            activeController = null;
        }
    };

    return checkFunc;
})();

window.jmpFetchPage = (() => {
    let fetchInProgress = false;

    return async function(url) {
        if (fetchInProgress) {
            throw new Error('Page fetch already in progress');
        }

        // Wait for API
        let attempts = 0;
        while (!window.api && attempts < 50) {
            await new Promise(resolve => setTimeout(resolve, 100));
            attempts++;
        }
        if (!window.api) {
            throw new Error('WebChannel not available');
        }

        fetchInProgress = true;

        return new Promise((resolve, reject) => {
            const handler = (html, finalUrl, hadCSP) => {
                window.api.system.pageContentReady.disconnect(handler);
                fetchInProgress = false;
                resolve({ html, finalUrl, hadCSP });
            };
            window.api.system.pageContentReady.connect(handler);
            window.api.system.fetchPageForCSPWorkaround(url);
        });
    };
})();
