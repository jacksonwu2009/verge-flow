# JNI names and the package resolver are called from native/bridge_android.c.
-keep class app.vergeflow.mobile.Core { *; }
-keep class app.vergeflow.mobile.FlowVpn {
    public java.lang.String ownerPackage(int,java.lang.String,int,java.lang.String,int);
}
-keepattributes InnerClasses,EnclosingMethod,Signature,RuntimeVisibleAnnotations
