class SessionNavigationPlugin {
    constructor({pageJs, appRouter, connectionManager, viewManager}) {
        this.pageJs = pageJs;
        this.appRouter = appRouter;
        this.connectionManager = connectionManager;
        this.viewManager = viewManager;

        this.originalLogout = appRouter.logout;
        this.originalHandleRoute = pageJs.handleRoute;
        this.originalBack = appRouter.back;
        this.logoutHook = this.onLogout.bind(this);
        this.handleRouteHook = this.onHandleRoute.bind(this);
        this.backHook = this.onBack.bind(this);
        this.navigateHook = this.onNavigate.bind(this);

        appRouter.logout = this.logoutHook;
        pageJs.handleRoute = this.handleRouteHook;
        // Installed before the poster flight, which calls it for any other Back.
        appRouter.back = this.backHook;
        window.navigation?.addEventListener?.('navigate', this.navigateHook);
        this.disposeHomeMotion = window.TigerestHomeMotion?.attach({router: appRouter, pageJs, manager: connectionManager, viewManager});
    }

    isLoggedIn() {
        return Boolean(this.connectionManager.currentApiClient?.()?.isLoggedIn?.());
    }

    // Signed out, Back ends on the client's server list instead of stopping
    // on the sign-in page.
    openServerList() {
        this.viewManager.disableRestoreOnCurrentViews?.();
        return Promise.resolve(window.tigerestSwitchServer());
    }

    onBack(...args) {
        // Nothing left behind the sign-in page: Emby's own Back does nothing.
        if (window.tigerestSwitchServer && !this.isLoggedIn() && this.viewManager.currentViewInfo?.()?.startup
            && !this.appRouter.canGoBack?.()) {
            return this.openServerList();
        }
        return this.originalBack?.apply(this.appRouter, args);
    }

    isDownloadedContent(params) {
        const parentId = params?.parentId;
        const itemId = params?.id;
        return parentId === 'downloads' ||
            (typeof parentId === 'string' && parentId.startsWith('local')) ||
            (typeof itemId === 'string' && itemId.startsWith('local'));
    }

    onLogout(apiClient) {
        window.TigerestCommunityReset?.();
        window.TigerestHomeMotion?.reset();
        const selectServerPath = '/startup/selectserver.html';
        const finishLogout = () => this.originalLogout.call(this.appRouter, apiClient);

        try {
            return Promise.resolve(this.pageJs.replace(selectServerPath, {}, false)).then(
                finishLogout,
                error => {
                    console.warn('Tigerest Theater: unable to replace logout history', error);
                    return this.originalLogout.call(this.appRouter, apiClient);
                },
            );
        } catch (error) {
            console.warn('Tigerest Theater: unable to replace logout history', error);
            return this.originalLogout.call(this.appRouter, apiClient);
        }
    }

    // Whether going back to this history entry stays on the server's sign-in
    // pages (or its downloads). The server's start page, pages that need a
    // signed-in user and Emby's own pages for finding and adding servers do
    // not: the client's server list stands in for the last ones, as
    // nativeshell.js does for their links.
    staysSignedOut(url) {
        let target;
        try { target = new URL(url).hash; } catch { return false; }
        if (!target.startsWith('#!/')) return false;
        const [pathname, query = ''] = target.slice(2).split('?');
        if (this.isDownloadedContent(Object.fromEntries(new URLSearchParams(query)))) return true;
        if (/^\/startup\/(?:selectserver|manualserver|welcome)\.html$/i.test(pathname)) return false;
        const route = this.pageJs.getRoute?.(pathname) || this.pageJs.callbacks?.[pathname.toUpperCase()];
        return Boolean(route?.anonymous);
    }

    // Every Back goes through the page history: Emby's header button, the
    // mouse and Android Back buttons and Apple's swipe. Going back from the
    // sign-in page to the server's start page, Emby's router leaves the
    // sign-in page on screen, so Back seemed to do nothing; it opens the
    // server list instead. Emby 4.10 replaces pageJs.handleRoute once it has
    // started, so this listens to the navigation itself.
    onNavigate(event) {
        const current = window.navigation?.currentEntry;
        if (event.navigationType !== 'traverse' || !event.destination?.sameDocument || !current
            || !(event.destination.index < current.index)) return;
        if (!window.tigerestSwitchServer || this.isLoggedIn() || !this.viewManager.currentViewInfo?.()?.startup) return;
        if (this.staysSignedOut(event.destination.url)) return;
        this.openServerList().catch(error => console.warn('Tigerest Theater: unable to open the server list', error));
    }

    onHandleRoute(ctx, route, signal) {
        if (!this.isLoggedIn() && !route?.anonymous && !this.isDownloadedContent(ctx?.params)) {
            this.viewManager.disableRestoreOnCurrentViews?.();
            return this.appRouter.beginConnectionWizard();
        }

        return this.originalHandleRoute.call(this.pageJs, ctx, route, signal);
    }

    destroy() {
        this.disposeHomeMotion?.();
        window.navigation?.removeEventListener?.('navigate', this.navigateHook);
        if (this.appRouter.back === this.backHook) {
            this.appRouter.back = this.originalBack;
        }
        if (this.appRouter.logout === this.logoutHook) {
            this.appRouter.logout = this.originalLogout;
        }
        if (this.pageJs.handleRoute === this.handleRouteHook) {
            this.pageJs.handleRoute = this.originalHandleRoute;
        }
    }
}

window._sessionNavigationPlugin = SessionNavigationPlugin;
