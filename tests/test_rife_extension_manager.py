import hashlib
import json
import mmap
import os
from pathlib import Path
import subprocess
import unittest
import zipfile
import test_rife_extension_package as fixture_api
import catalog_rife_cpp


class NativeManagerTests(unittest.TestCase):
    def setUp(self):
        self.fixture=fixture_api.ExtensionPackageTests();self.fixture.setUp()
        self.addCleanup(self.fixture.doCleanups)
        self.root=self.fixture.root
        self.data=self.root/'共享扩展'
        self.catalog=self.root/'catalog.json'
        self.host=os.environ['RIFE_EXTENSION_MANAGER_HOST']

    def run_host(self,action=None,*,free='default',option='',catalog=None):
        value=dict(catalog or self.fixture.catalog,testArchive=str(self.fixture.archive))
        self.catalog.write_text(json.dumps(value),encoding='utf-8')
        environment=dict(os.environ,QT_FORCE_STDERR_LOGGING="1")
        if 'testGpuReport' in value:
            environment.pop('CUDA_VISIBLE_DEVICES',None);environment.pop('CUDA_DEVICE_ORDER',None)
            environment.update(value.get('testGpuEnvironment',{}))
        result=subprocess.run([self.host,str(action or self.fixture.archive),str(self.catalog),
            str(self.data),'2.1.2',str(free),option],capture_output=True,timeout=25,env=environment)
        self.assertEqual(result.returncode,0,result.stderr.decode(errors='replace'))
        self.assertTrue(result.stdout.startswith(b'{'),repr((result.stdout,result.stderr)))
        self.log=result.stderr
        return json.loads(result.stdout)

    def test_only_successful_changes_notify_before_final_status(self):
        changed=['packageChanged','finishedStatus']
        self.assertEqual(self.run_host(free=0)['events'],['finishedStatus'])
        installed=self.run_host()
        self.assertEqual(installed['events'],changed)
        self.assertEqual(self.run_host('initialize')['events'],['finishedStatus'])
        removed=self.run_host('remove',option=installed['status']['installedVersion'])
        self.assertEqual(removed['events'],changed)

    def test_damaged_plugin_detail_only_in_log(self):
        archive=self.rife_cpp()
        plugin=Path(self.run_host(archive)['paths']['rifeCpp'])
        plugin.write_bytes(b'broken')
        for action in ('initialize',archive):
            failed=self.run_host(action)
            self.assertFalse(failed['ok'])
            self.assertIn('核验失败',failed['error'])
            self.assertEqual(failed['status']['error'],failed['error'])
            self.assertNotIn('rifecpp.dll',str(failed['status']))
            self.assertIn(b'Corrupt installed file hash',self.log)
            self.assertIn(b'rifecpp.dll',self.log)

    def test_atomic_import_immediate_use_and_shared_single_copy(self):
        report=self.run_host()
        self.assertTrue(report['ok'],report)
        self.assertEqual(report['status']['state'],'ready')
        self.assertIn('runtime',report['paths'])
        before=(self.data/'active.json').read_bytes()
        loaded=self.run_host('initialize')
        self.assertTrue(loaded['ok'],loaded)
        self.assertEqual(loaded['status']['state'],'ready')
        runtime=Path(loaded['paths']['runtime'])
        self.assertEqual((runtime/'fixture.dll').read_bytes(),b'isolated-runtime-test-fixture')
        self.assertTrue(self.run_host()['ok'])
        self.assertEqual((self.data/'active.json').read_bytes(),before)
        self.assertEqual(len(list((self.data/'versions').iterdir())),1)

    def rife_cpp(self,version='0.2.1',plugin=b'plugin'):
        archive=self.root/'rife.cpp.zip'
        with zipfile.ZipFile(archive,'w') as target:
            target.writestr('rife.cpp/rifecpp.dll',plugin)
            target.mkdir('rife.cpp/models')
            target.writestr('rife.cpp/models/rife.gguf',b'weights')
        item=catalog_rife_cpp.entry(archive,version,'a'*40,'2.1.2','3.0.0')
        item.pop('url') # As the fixture's package: for offline import only.
        self.fixture.catalog['packages'].append(item)
        return archive

    def test_both_engines_are_leased_regardless_of_install_order(self):
        archive=self.rife_cpp()
        packages=self.run_host('packageSelection')['packages']
        self.assertEqual([(x['id'],x['engine']) for x in packages],[('rife-cpp','rife.cpp'),('rife-test-win64','TensorRT')])
        for index,order in enumerate(((None,archive),(archive,None))):
            self.data=self.root/f'order{index}'
            for package in order:
                installed=self.run_host(package)
                self.assertEqual(installed['status']['state'],'ready')
                self.assertEqual(installed['leaseCount'],1)
            loaded=self.run_host('initialize')
            self.assertTrue(loaded['ok'],loaded)
            self.assertEqual(loaded['leaseCount'],2)
            paths=loaded['paths']
            self.assertEqual(Path(paths['rifeCpp']).read_bytes(),b'plugin')
            self.assertIn('runtime',paths)
            self.assertEqual(paths['versionKey'],paths['rifeCppVersionKey'])
            self.assertNotEqual(paths['versionKey'],paths['tensorRtVersionKey'])

    def test_broken_package_does_not_disable_other_engine(self):
        archive=self.rife_cpp()
        for index,cpp in enumerate((True,False)):
            self.data=self.root/f'broken{index}'
            trt=self.run_host()['status']['installedVersion']
            plugin=self.run_host(archive)['status']['installedVersion']
            target=self.data/'versions'/(plugin if cpp else trt)
            (target/('rife.cpp/rifecpp.dll' if cpp else 'runtime/fixture.dll')).write_bytes(b'broken')
            loaded=self.run_host('initialize',option='remove:'+(plugin if cpp else trt))
            self.assertTrue(loaded['ok'],loaded)
            self.assertEqual(loaded['leaseCount'],1)
            self.assertEqual(loaded['paths']['versionKey'],trt if cpp else plugin)
            self.assertNotIn('rifeCpp' if cpp else 'runtime',loaded['paths'])
            self.assertTrue(loaded['status']['rifeCppError' if cpp else 'tensorRtError'])
            self.assertEqual(loaded['status']['rifeCppVersionKey'],plugin)
            self.assertFalse(loaded['removalStatus'].get('rifeCppError' if cpp else 'tensorRtError'))

    def test_removing_last_installed_package_keeps_earlier_engine(self):
        trt=self.run_host()['status']['installedVersion']
        plugin=self.run_host(self.rife_cpp())['status']['installedVersion']
        self.assertTrue(self.run_host('remove',option=plugin)['ok'])
        self.assertEqual(self.run_host('initialize')['paths']['versionKey'],trt)

    def cache_plugin(self,version='0.2.3'):
        archive=self.rife_cpp(version,b'new plugin')
        item=self.fixture.catalog['packages'][-1]
        item['url']='https://example.invalid/rife-cpp.zip'
        cache=self.data/'downloads'
        cache.mkdir(parents=True,exist_ok=True)
        (cache/(item['sha256']+'.zip.part')).write_bytes(archive.read_bytes())

    def test_auto_download_keeps_existing_tensor_rt(self):
        self.assertTrue(self.run_host()['ok'])
        self.cache_plugin()
        report=self.run_host('initialize',option='auto')
        self.assertTrue(report['started'])
        self.assertEqual(report['requested'],'rife-cpp')
        self.assertFalse(report['duplicate'])
        self.assertFalse(report['repeated'])
        self.assertEqual(report['after']['runtime'],report['paths']['runtime'])
        self.assertIn('rifeCpp',report['after'])
        self.assertFalse(self.run_host('initialize',option='auto')['started'])

    def test_auto_download_respects_removal_across_versions_until_reenabled(self):
        self.cache_plugin()
        first=self.run_host('initialize',option='auto')
        key=first['after']['rifeCppVersionKey']
        self.assertTrue(self.run_host('remove',option=key)['ok'])
        restarted=self.run_host('initialize',option='auto')
        self.assertFalse(restarted['started'])
        self.assertEqual(restarted['rifeCppDownload'],'rife-cpp')
        self.assertTrue(self.run_host('downloadCpp')['ok'])
        self.assertTrue(self.run_host('remove',option=key)['ok'])
        self.fixture.catalog['previousPackages']=[self.fixture.catalog['packages'].pop()]
        self.cache_plugin('0.2.4')
        self.assertFalse(self.run_host('initialize',option='auto')['started'])
        self.assertTrue(self.run_host('initialize',option='autoEnable')['started'])

    def test_remove_previous_version_suppresses_current_download(self):
        old=self.run_host(self.rife_cpp())
        self.fixture.catalog['previousPackages']=[self.fixture.catalog['packages'].pop()]
        self.cache_plugin()
        self.assertTrue(self.run_host('remove',option=old['paths']['versionKey'])['ok'])
        self.assertFalse(self.run_host('initialize',option='auto')['started'])
        self.assertTrue(self.run_host('downloadCpp')['ok'])

    def test_reenable_clears_removal_even_if_download_fails(self):
        self.cache_plugin()
        key=self.run_host('downloadCpp')['paths']['rifeCppVersionKey']
        self.assertTrue(self.run_host('remove',option=key)['ok'])
        failed=self.run_host('initialize',option='autoEnable',free=0)
        self.assertEqual(failed['autoState'],'error')
        self.assertFalse(failed['repeated'])
        self.assertTrue(self.run_host('initialize',option='auto')['started'])

    def test_reinstall_only_damaged_downloadable_plugin(self):
        trt=self.run_host()['paths']['runtime']
        self.cache_plugin()
        plugin=self.run_host('downloadCpp')['paths']
        option='repair:'+plugin['rifeCppVersionKey']
        self.assertFalse(self.run_host('initialize',option=option)['accepted'])
        Path(plugin['rifeCpp']).write_bytes(b'broken')
        item=self.fixture.catalog['packages'][-1]
        url=item.pop('url')
        self.assertFalse(self.run_host('initialize',option=option)['accepted'])
        item['url']=url
        bad=self.run_host('initialize',option='repair:'+self.run_host('initialize')['paths']['tensorRtVersionKey'])
        self.assertFalse(bad['accepted'])
        repaired=self.run_host('initialize',option=option)
        self.assertTrue(repaired['accepted'])
        packages=repaired['status']['installedPackages']
        self.assertEqual([p['engine'] for p in packages if p.get('canReinstall')],['rife.cpp'])
        self.assertEqual(repaired['after']['runtime'],trt)
        self.assertEqual(Path(repaired['after']['rifeCpp']).read_bytes(),b'new plugin')
        self.assertFalse(repaired['repairStatus']['rifeCppError'])
        self.assertFalse(any(p.get('canReinstall') for p in repaired['repairStatus']['installedPackages']))

    def test_operation_errors_are_logged(self):
        for option,free in [('cancel','default'),('',0)]:
            failed=self.run_host(option=option,free=free)
            self.assertFalse(failed['ok'])
            self.assertIn(failed['error'].encode(),self.log)

    def test_auto_download_retries_failure_on_restart(self):
        self.cache_plugin()
        failed=self.run_host('initialize',option='auto',free=0)
        self.assertEqual(failed['autoState'],'error')
        self.assertFalse(failed['repeated'])
        self.assertTrue(self.run_host('initialize',option='auto')['started'])

    def test_auto_download_never_requests_tensor_rt(self):
        self.fixture.item['url']='https://example.invalid/trt.zip'
        self.assertFalse(self.run_host('initialize',option='auto')['started'])
        self.cache_plugin()
        report=self.run_host('initialize',option='auto')
        self.assertTrue(report['started'])
        self.assertEqual(report['requested'],'rife-cpp')
        self.assertNotIn('runtime',report['after'])

    def test_auto_download_skips_usable_previous_plugin(self):
        old=self.run_host(self.rife_cpp())
        self.fixture.catalog['previousPackages']=[self.fixture.catalog['packages'].pop()]
        self.cache_plugin()
        self.assertFalse(self.run_host('initialize',option='auto')['started'])
        Path(old['paths']['rifeCpp']).write_bytes(b'broken')
        report=self.run_host('initialize',option='auto')
        self.assertTrue(report['started'])
        self.assertEqual(Path(report['after']['rifeCpp']).read_bytes(),b'new plugin')

    def test_auto_download_failure_allows_only_manual_retry_until_restart(self):
        for option,free,state in [('autoCancel','default','cancelled'),('autoFail',0,'error')]:
            self.data=self.root/option
            self.fixture.catalog['packages']=[self.fixture.item]
            self.cache_plugin()
            report=self.run_host('initialize',option=option,free=free)
            self.assertTrue(report['started'])
            self.assertFalse(report['duplicate'])
            self.assertFalse(report['repeated'])
            self.assertEqual(report['autoState'],state)
            self.assertTrue(report['manualRetry'])

    def test_download_only_the_requested_engine(self):
        archive=self.rife_cpp()
        cache=self.data/'downloads'
        cache.mkdir(parents=True)
        for item,path in zip(self.fixture.catalog['packages'],(self.fixture.archive,archive)):
            item['url']='https://example.invalid/'+item['id']+'.zip'
            (cache/(item['sha256']+'.zip.part')).write_bytes(path.read_bytes())
        empty=self.run_host('initialize')
        self.assertEqual(empty['rifeCppDownload'],'rife-cpp')
        self.assertEqual(empty['tensorRtDownload'],'rife-test-win64')
        report=self.run_host('downloadCpp')
        self.assertEqual(report['events'],['packageChanged','finishedStatus'])
        self.assertTrue(report['ok'],report)
        self.assertIn('rifeCpp',report['paths'])
        self.assertNotIn('runtime',report['paths'])
        self.assertEqual(report['leaseCount'],1)
        self.assertEqual(report['rifeCppDownload'],'')
        self.assertEqual(report['tensorRtDownload'],'rife-test-win64')
        report=self.run_host('downloadTensorRT')
        self.assertTrue(report['ok'],report)
        loaded=self.run_host('initialize')
        self.assertEqual(loaded['leaseCount'],2)
        self.assertEqual(loaded['rifeCppDownload'],'')
        self.assertEqual(loaded['tensorRtDownload'],'')

    def test_tensor_rt_installed_needs_only_the_plugin(self):
        self.rife_cpp()
        for item in self.fixture.catalog['packages']:
            item['url']='https://example.invalid/'+item['id']+'.zip'
        self.assertTrue(self.run_host()['ok'])
        loaded=self.run_host('initialize')
        self.assertEqual(loaded['rifeCppDownload'],'rife-cpp')
        self.assertEqual(loaded['tensorRtDownload'],'')
        self.assertIn('runtime',loaded['paths'])

    def test_remove_leased_fallback_keeps_current_engine(self):
        old=self.run_host()['status']['installedVersion']
        active=self.run_host(self.rife_cpp())['status']['installedVersion']
        report=self.run_host('initialize',option='remove:'+old)
        installed=report['status']['installedPackages']
        self.assertEqual({x['versionKey']:x['unpackedSize'] for x in installed},
                         {old:self.fixture.item['unpackedSize'],active:self.fixture.catalog['packages'][-1]['unpackedSize']})
        self.assertTrue(report['removalOk'],report)
        self.assertEqual(report['removalStatus']['state'],'ready')
        self.assertEqual(report['removalStatus']['installedVersion'],active)
        self.assertEqual([x['versionKey'] for x in report['removalStatus']['installedPackages']],[active])
        self.assertTrue(report['removalStatus']['removalPending'])
        self.assertEqual(self.run_host('initialize')['paths']['versionKey'],active)
        self.assertFalse((self.data/'versions'/old).exists())

    def test_corrupt_previous_package_is_rejected(self):
        self.run_host(self.rife_cpp())
        self.fixture.catalog['previousPackages']=[self.fixture.catalog['packages'].pop()]
        self.rife_cpp('0.2.3',b'new plugin')
        plugin=Path(self.run_host('initialize')['paths']['rifeCpp'])
        plugin.write_bytes(b'broken')
        self.assertFalse(self.run_host('initialize')['ok'])

    def test_previous_package_is_verified_until_replaced(self):
        old=self.run_host(self.rife_cpp())['status']['installedVersion']
        self.fixture.catalog['previousPackages']=[self.fixture.catalog['packages'].pop()]
        archive=self.rife_cpp('0.2.3',b'new plugin')
        self.fixture.archive=archive
        loaded=self.run_host('initialize',option='busyInitialize')
        self.assertTrue(loaded['ok'],loaded)
        self.assertTrue(loaded['status']['installedPackages'][0]['updateAvailable'])
        self.assertTrue(loaded['secondOk'])
        self.assertTrue(loaded['secondStatus']['restartRequired'])
        self.assertEqual(loaded['secondPaths'],loaded['paths'])
        plugin=Path(loaded['paths']['rifeCpp'])
        self.assertEqual(plugin.read_bytes(),b'plugin')

        current=self.run_host('initialize')
        self.assertEqual(Path(current['paths']['rifeCpp']).read_bytes(),b'new plugin')
        self.assertFalse(current['status']['installedPackages'][0]['updateAvailable'])
        self.assertFalse((self.data/'versions'/old).exists())

    def test_incompatible_previous_package_can_only_be_removed(self):
        old=self.run_host(self.rife_cpp())['status']['installedVersion']
        self.fixture.catalog['previousPackages']=[dict(self.fixture.catalog['packages'].pop(),minAppVersion='2.1.3')]
        self.rife_cpp('0.2.3',b'new plugin')
        loaded=self.run_host('initialize')
        self.assertEqual(loaded['paths'],{})
        self.assertFalse(loaded['error'])
        self.assertEqual(loaded['status']['state'],'updateRequired')
        self.assertTrue(loaded['status']['installedPackages'][0]['updateAvailable'])
        self.assertTrue(self.run_host('remove',option=old)['ok'])
        self.assertFalse((self.data/'versions'/old).exists())

    def architecture_catalog(self,count,major,minor):
        common=dict(self.fixture.item,url='https://example.invalid/full.zip')
        packages=[dict(common,id='rife-full')]
        for architecture in ('sm75','sm80','sm86','sm89','sm90','sm100','sm120'):
            packages.append(dict(common,id='rife-'+architecture,gpuArchitecture=architecture,
                                 url='https://example.invalid/'+architecture+'.zip'))
        return {'schemaVersion':1,'packages':packages,'testGpuCount':count,'testGpuMajor':major,'testGpuMinor':minor}

    def test_single_cuda_device_selects_all_existing_architectures(self):
        for major,minor,expected in ((7,5,'sm75'),(8,0,'sm80'),(8,6,'sm86'),(8,9,'sm89'),
                                    (9,0,'sm90'),(10,0,'sm100'),(12,0,'sm120')):
            with self.subTest(capability=(major,minor)):
                result=self.run_host('packageSelection',catalog=self.architecture_catalog(1,major,minor))
                self.assertEqual(result['recommendedPackageId'],'rife-'+expected)
                self.assertEqual(result['packages'][0]['id'],'rife-'+expected)
                self.assertEqual({x['id'] for x in result['packages']},{'rife-full','rife-'+expected})

    def test_unknown_missing_or_multiple_devices_use_full_package(self):
        for count,major,minor in ((0,0,0),(2,8,9),(-1,8,9),(1,12,1),(1,6,1),(1,0,0)):
            with self.subTest(gpu=(count,major,minor)):
                result=self.run_host('packageSelection',catalog=self.architecture_catalog(count,major,minor))
                self.assertEqual(result['recommendedPackageId'],'rife-full')
                self.assertEqual([x['id'] for x in result['packages']],['rife-full'])

    def test_missing_or_incompatible_variant_falls_back_without_guessing(self):
        catalog=self.architecture_catalog(1,8,9)
        catalog['packages']=[x for x in catalog['packages'] if x['id']!='rife-sm89']
        self.assertEqual(self.run_host('packageSelection',catalog=catalog)['recommendedPackageId'],'rife-full')
        catalog=self.architecture_catalog(1,8,9)
        next(x for x in catalog['packages'] if x['id']=='rife-sm89')['abi']='incompatible'
        self.assertEqual(self.run_host('packageSelection',catalog=catalog)['recommendedPackageId'],'rife-full')
        catalog=self.architecture_catalog(1,12,1);catalog['packages'].pop(0)
        result=self.run_host('packageSelection',catalog=catalog)
        self.assertEqual(result['packages'],[])
        self.assertEqual(result['recommendedPackageId'],'')

    def test_isolated_gpu_report_accepts_one_device_and_fails_closed(self):
        for report,expected in (('8.9\r\n','sm89'),('12.0\n','sm120'),(' 7.5 \n','sm75'),
                                ('8.9\n8.9\n','full'),('8.9\n8.6\n','full'),('', 'full'),
                                ('[N/A]\n','full'),('12.1\n','full'),('GPU 0: 8.9','full'),
                                ('8.9\nwarning','full')):
            with self.subTest(report=report):
                catalog=dict(self.fixture.catalog,testGpuReport=report)
                self.assertEqual(self.run_host('parseGpuReport',catalog=catalog)['architecture'],expected)

    def install_architecture_fixture(self):
        full=dict(self.fixture.item,url='https://example.invalid/full.zip')
        self.fixture.architecture_runtime()
        small=self.fixture.build_architecture('sm89')
        small['url']='https://example.invalid/sm89.zip'
        self.fixture.archive=self.root/'sm89.zip'
        self.fixture.catalog={'schemaVersion':1,'packages':[full,small]}
        imported=self.run_host()
        self.assertTrue(imported['ok'],imported)
        return imported['status']['installedVersion']

    def test_installed_sm_package_cannot_start_with_uncertain_gpu_environment(self):
        installed=self.install_architecture_fixture()
        active=(self.data/'active.json').read_bytes()
        for key in ('CUDA_VISIBLE_DEVICES','CUDA_DEVICE_ORDER'):
            with self.subTest(environment=key):
                catalog=dict(self.fixture.catalog,testGpuReport='8.9\n',testGpuEnvironment={key:'0'})
                loaded=self.run_host('initialize',catalog=catalog)
                self.assertFalse(loaded['ok'],loaded)
                self.assertEqual(loaded['paths'],{})
                self.assertEqual(loaded['leaseCount'],0)
                self.assertEqual(loaded['status']['state'],'error')
                self.assertFalse(loaded['status']['busy'])
                self.assertEqual(loaded['status']['installedVersion'],installed)
                self.assertEqual(loaded['status']['recommendedPackageId'],'rife-test-win64')
                self.assertTrue(loaded['status']['packages'][0]['downloadAvailable'])
                self.assertEqual(loaded['tensorRtDownload'],'rife-test-win64')
                self.assertRegex(loaded['error'],'matching|full')
                self.assertEqual((self.data/'active.json').read_bytes(),active)
                self.assertTrue((self.data/'versions'/installed/'runtime/runtime.json').is_file())

    def test_installed_sm_package_requires_matching_single_known_gpu(self):
        installed=self.install_architecture_fixture()
        for report in ('8.6\n','[N/A]\n','8.9\n8.9\n','12.1\n'):
            with self.subTest(report=report):
                catalog=dict(self.fixture.catalog,testGpuReport=report)
                loaded=self.run_host('initialize',catalog=catalog)
                self.assertFalse(loaded['ok'],loaded)
                self.assertEqual(loaded['paths'],{})
                self.assertEqual(loaded['leaseCount'],0)
                self.assertEqual(loaded['status']['installedVersion'],installed)
                self.assertEqual(loaded['status']['recommendedPackageId'],'rife-test-win64')
                self.assertTrue(loaded['status']['packages'][0]['downloadAvailable'])
                self.assertEqual(loaded['tensorRtDownload'],'rife-test-win64')
        matching=self.run_host('initialize',catalog=dict(self.fixture.catalog,testGpuReport='8.9\n'))
        self.assertTrue(matching['ok'],matching)
        self.assertEqual(matching['status']['state'],'ready')
        self.assertEqual(matching['paths']['versionKey'],installed)
        self.assertEqual(matching['leaseCount'],1)
        self.assertEqual(matching['tensorRtDownload'],'')

    def test_legacy_full_package_starts_when_gpu_is_unknown_or_different(self):
        target=self.root/'legacy.zip'
        with zipfile.ZipFile(self.fixture.archive) as source,zipfile.ZipFile(target,'w') as output:
            for info in source.infolist():
                data=source.read(info)
                if info.filename=='extension.json':
                    manifest=json.loads(data);manifest.pop('gpuArchitecture')
                    data=json.dumps(manifest).encode()
                    self.fixture.item['manifestSha256']=hashlib.sha256(data).hexdigest()
                output.writestr(info,data)
        self.fixture.item.pop('gpuArchitecture')
        self.fixture.item['sha256']=hashlib.sha256(target.read_bytes()).hexdigest()
        self.fixture.item['downloadSize']=target.stat().st_size
        with zipfile.ZipFile(target) as archive:
            self.fixture.item['unpackedSize']=sum(x.file_size for x in archive.infolist())
        self.fixture.archive=target
        self.assertTrue(self.run_host()['ok'])
        for report in ('[N/A]\n','8.6\n','8.9\n8.6\n'):
            with self.subTest(report=report):
                loaded=self.run_host('initialize',catalog=dict(self.fixture.catalog,testGpuReport=report))
                self.assertTrue(loaded['ok'],loaded)
                self.assertEqual(loaded['status']['state'],'ready')
                self.assertEqual(loaded['leaseCount'],1)

    def test_failures_cancel_and_space_preserve_active(self):
        self.assertTrue(self.run_host()['ok'])
        before=(self.data/'active.json').read_bytes()
        item=dict(self.fixture.item,sha256='0'*64)
        bad=self.run_host(catalog={'schemaVersion':1,'packages':[item]})
        self.assertFalse(bad['ok']);self.assertIn('trusted catalog',bad['error'])
        self.assertFalse(self.run_host(free=0)['ok'])
        cancelled=self.run_host(option='cancel')
        self.assertFalse(cancelled['ok']);self.assertIn('cancelled',cancelled['error'])
        self.assertEqual((self.data/'active.json').read_bytes(),before)

    def test_startup_rehash_rejects_corruption_and_extra_file(self):
        self.assertTrue(self.run_host()['ok'])
        loaded=self.run_host('initialize');runtime=Path(loaded['paths']['runtime'])
        payload=runtime/'fixture.dll';original=payload.read_bytes()
        payload.write_bytes(b'x'*len(original))
        bad=self.run_host('initialize')
        self.assertFalse(bad['ok']);self.assertIn(b'hash',self.log);self.assertEqual(bad['paths'],{})
        payload.write_bytes(original)
        (runtime/'unlisted.py').write_bytes(b'bad')
        bad=self.run_host('initialize')
        self.assertFalse(bad['ok']);self.assertIn(b'Unlisted',self.log)

    def test_unchanged_warm_start_reuses_verified_files(self):
        self.assertTrue(self.run_host()['ok'])
        cold=self.run_host('initialize')
        self.assertTrue(cold['ok'],cold)
        self.assertGreater(cold['status'].get('verificationHashedBytes',0),0)
        warm=self.run_host('initialize')
        self.assertTrue(warm['ok'],warm)
        self.assertEqual(warm['status'].get('verificationHashedBytes'),0)
        self.assertGreater(warm['status'].get('verificationCachedFiles',0),0)

    def test_cached_file_write_with_restored_mtime_is_revalidated(self):
        self.assertTrue(self.run_host()['ok'])
        loaded=self.run_host('initialize')
        payload=Path(loaded['paths']['runtime'])/'fixture.dll'
        before=payload.stat()
        payload.write_bytes(b'x'*before.st_size)
        os.utime(payload,ns=(before.st_atime_ns,before.st_mtime_ns))
        failed=self.run_host('initialize')
        self.assertFalse(failed['ok'],failed)
        self.assertIn(b'hash',self.log)
        self.assertEqual(failed['paths'],{})

    def test_modified_receipt_requires_full_verification(self):
        self.assertTrue(self.run_host()['ok'])
        self.assertTrue(self.run_host('initialize')['ok'])
        receipts=list((self.data/'verification').glob('*.bin'))
        self.assertEqual(len(receipts),1)
        receipts[0].write_bytes(b'forged verification record')
        loaded=self.run_host('initialize')
        self.assertTrue(loaded['ok'],loaded)
        self.assertGreater(loaded['status']['verificationHashedBytes'],0)
        self.assertEqual(loaded['status']['verificationCachedFiles'],0)

    def test_cached_mapped_write_is_revalidated(self):
        self.assertTrue(self.run_host()['ok'])
        loaded=self.run_host('initialize')
        payload=Path(loaded['paths']['runtime'])/'fixture.dll'
        with payload.open('r+b') as file:
            with mmap.mmap(file.fileno(),0,access=mmap.ACCESS_WRITE) as view:
                view[:]=b'x'*len(view)
                view.flush()
        failed=self.run_host('initialize')
        self.assertFalse(failed['ok'],failed)
        self.assertIn(b'hash',self.log)
        self.assertEqual(failed['paths'],{})

    def test_live_mapped_writer_cannot_create_or_reuse_receipts(self):
        self.assertTrue(self.run_host()['ok'])
        loaded=self.run_host('initialize')
        payload=Path(loaded['paths']['runtime'])/'fixture.dll'
        original=payload.read_bytes()
        with payload.open('r+b') as file:
            with mmap.mmap(file.fileno(),0,access=mmap.ACCESS_WRITE) as view:
                for content in [original,b'x'*len(original),original]:
                    view[:]=content
                    view.flush()
                    held=self.run_host('initialize')
                    self.assertFalse(held['ok'],held)
                    self.assertEqual(held['paths'],{})
        self.assertTrue(self.run_host('initialize')['ok'])

    def test_corrupt_trusted_extension_can_be_removed_and_imported_again(self):
        self.assertTrue(self.run_host()['ok'])
        loaded=self.run_host('initialize');runtime=Path(loaded['paths']['runtime'])
        (runtime/'fixture.dll').write_bytes(b'corrupt')
        failed=self.run_host('initialize')
        self.assertFalse(failed['ok']);self.assertEqual(failed['paths'],{})
        self.assertEqual(failed['status'].get('installedVersion'),loaded['paths']['versionKey'])
        removed=self.run_host('remove',option=failed['status']['installedVersion'])
        self.assertTrue(removed['ok']);self.assertFalse(removed['status'].get('installedVersion'))
        self.assertTrue(self.run_host()['ok'])
        self.assertTrue(self.run_host('initialize')['ok'])

    def test_untrusted_active_identity_does_not_expose_a_removal_key(self):
        self.assertTrue(self.run_host()['ok'])
        active=json.loads((self.data/'active.json').read_text())
        active['sha256']='0'*64
        (self.data/'active.json').write_text(json.dumps(active))
        failed=self.run_host('initialize')
        self.assertFalse(failed['ok']);self.assertEqual(failed['paths'],{})
        self.assertNotIn('installedVersion',failed['status'])

    def test_same_manager_clears_key_after_removing_corrupt_extension(self):
        self.assertTrue(self.run_host()['ok'])
        loaded=self.run_host('initialize');runtime=Path(loaded['paths']['runtime'])
        (runtime/'fixture.dll').write_bytes(b'corrupt')
        report=self.run_host('initialize',option='corruptRemove')
        self.assertFalse(report['ok']);self.assertTrue(report['removalOk'],report)
        self.assertFalse(report['removalStatus'].get('installedVersion'),report)

    def test_leased_version_is_retained_then_removed_on_next_start(self):
        self.assertTrue(self.run_host()['ok'])
        report=self.run_host('initialize',option='lease')
        self.assertTrue(report['heldRuntimeExists'],report)
        self.assertEqual(report['paths']['runtime'],report['secondPaths']['runtime'])
        self.assertTrue(report['removalStatus']['removalPending'])
        self.assertTrue(self.run_host('initialize')['ok'])
        self.assertEqual(list((self.data/'versions').iterdir()),[])
        self.assertFalse((self.data/'active.json').exists())

    def test_removal_rejects_foreign_path(self):
        self.assertTrue(self.run_host()['ok'])
        before=(self.data/'active.json').read_bytes()
        report=self.run_host('remove',option='../outside')
        self.assertFalse(report['ok']);self.assertIn('installed version',report['error'])
        self.assertEqual((self.data/'active.json').read_bytes(),before)

    def test_reinstall_cancels_pending_removal(self):
        self.assertTrue(self.run_host()['ok'])
        report=self.run_host('initialize',option='reinstall')
        self.assertTrue(report['reinstallOk'],report)
        loaded=self.run_host('initialize')
        self.assertTrue(loaded['ok'],loaded)
        self.assertTrue(Path(loaded['paths']['runtime']).is_dir())

    def test_completion_status_reentry_keeps_new_operation_busy(self):
        report=self.run_host(option='reenter')
        self.assertTrue(report['ok'],report)
        self.assertFalse(report['busyLostWhileInstalling'],report)

    def test_duplicate_request_does_not_finish_the_active_install(self):
        report=self.run_host(option='duplicate')
        self.assertTrue(report['ok'],report)
        self.assertEqual(report['completions'],1,report)
        self.assertEqual(report['rejections'],1,report)
        self.assertFalse(report['status']['busy'],report)
        self.assertTrue((self.data/'active.json').is_file())

    def test_loaded_runtime_cannot_be_reinitialized_without_restart(self):
        self.assertTrue(self.run_host()['ok'])
        report=self.run_host('initialize',option='doubleInitialize')
        self.assertFalse(report['secondOk'],report)
        self.assertIn('restart',report['secondError'])
        self.assertEqual(report['paths'],report['secondPaths'])

    def test_busy_initialize_with_loaded_lease_does_not_finish_active_install(self):
        self.assertTrue(self.run_host()['ok'])
        report=self.run_host('initialize',option='busyInitialize')
        self.assertTrue(report['secondOk'],report)
        self.assertEqual(report['secondCompletions'],1,report)
        self.assertEqual(report['rejections'],1,report)
        self.assertEqual(report['paths'],report['secondPaths'])

    def test_cancelled_startup_does_not_remove_pending_version(self):
        self.assertTrue(self.run_host()['ok'])
        self.assertTrue(self.run_host('initialize',option='lease')['heldRuntimeExists'])
        report=self.run_host('initialize',option='cancel')
        self.assertFalse(report['ok'],report)
        self.assertIn('cancelled',report['error'])
        self.assertEqual(len(list((self.data/'versions').iterdir())),1)

    def test_actual_other_process_lease_prevents_removal(self):
        self.assertTrue(self.run_host()['ok'])
        holder=subprocess.Popen([self.host,'initialize',str(self.catalog),str(self.data),'2.1.2','default','hold'],
            stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
        try:
            report=json.loads(holder.stdout.readline())
            self.assertTrue(report['ok'],report)
            key=report['paths']['versionKey'];runtime=Path(report['paths']['runtime'])
            removed=self.run_host('remove',option=key)
            self.assertTrue(removed['ok'],removed)
            self.assertTrue(removed['status']['removalPending'])
            self.assertTrue(runtime.is_dir())
        finally:
            try:holder.communicate(input=b'\n',timeout=5)
            except subprocess.TimeoutExpired:
                holder.kill();holder.communicate()
        self.assertEqual(holder.returncode,0)
        self.assertTrue(self.run_host('initialize')['ok'])
        self.assertFalse(runtime.exists())


if __name__=='__main__':unittest.main()
