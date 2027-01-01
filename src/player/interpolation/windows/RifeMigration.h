#pragma once
#include <QSettings>

namespace rife {
// Keep the notice across an exit during playback. Only a profile that started
// on TensorRT needs it, and a later reinstall must not show it again.
class RifeMigration {
public:
    explicit RifeMigration(const QString& file):settings(file,QSettings::IniFormat){}
    void start(const QVariantMap& runtime){
        if(runtime.value("tensorRTReady").toBool()&&!runtime.value("rifeCppReady").toBool()&&!settings.contains("notice"))
            settings.setValue("notice","pending");
    }
    bool pending(const QVariantMap& runtime)const{
        return runtime.value("tensorRTReady").toBool()&&runtime.value("rifeCppReady").toBool()&&
            settings.value("notice").toString()=="pending";
    }
    void acknowledge(){settings.setValue("notice","shown");}
private:
    QSettings settings;
};
}
